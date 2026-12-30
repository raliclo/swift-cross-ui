import Foundation

/// How a script and its value cross into the page and back, the same for every engine.
///
/// The function runs inside a wrapper that awaits it and answers with a JSON string, so an engine only has to wait for
/// a promise of a string: what the engines make of numbers, dates, `undefined` and thrown errors differs, JSON does not.
///
/// 腳本與其值如何進出頁面，每個引擎都相同。函式在一個包裝中執行，包裝等待它並以 JSON 字串回答，所以引擎只需等待「字串的 promise」：各引擎對數字、
/// 日期、`undefined` 與丟出的錯誤處理各異,JSON 則否。
enum WebPageScript {
    static func expression(body: String, arguments: [String: Any]) throws -> String {
        let names = arguments.keys.sorted()
        let values = names.map { arguments[$0]! }
        guard JSONSerialization.isValidJSONObject(values) else {
            throw WebPage.JavaScriptError(
                message: "an argument is not a string, number, boolean, null, array or dictionary"
            )
        }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: values), as: UTF8.self)
        return """
            (async()=>{try{const v=await(async function(\(names.joined(separator: ","))){\(body)
            }).apply(undefined,\(json));return JSON.stringify(v===undefined?{}:{value:v})}\
            catch(e){return JSON.stringify({error:String((e&&e.message)||e)})}})()
            """
    }

    static func value(from answer: String) throws -> Any? {
        let answer = try JSONDecoder().decode(Answer.self, from: Data(answer.utf8))
        if let error = answer.error { throw WebPage.JavaScriptError(message: error) }
        return answer.value?.any
    }

    private struct Answer: Decodable {
        var value: JSONValue?
        var error: String?

        enum CodingKeys: CodingKey { case value, error }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            error = try container.decodeIfPresent(String.self, forKey: .error)
            // `decode`, not `decodeIfPresent`: null is a value, no key is undefined.
            // 用 `decode` 而非 `decodeIfPresent`:null 是一個值，沒有這個鍵才是 undefined。
            value = container.contains(.value) ? try container.decode(JSONValue.self, forKey: .value) : nil
        }
    }
}

/// A JSON value. 一個 JSON 值。
@_spi(Backends)
public enum JSONValue: Decodable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    /// Parses `text`, which may be a bare string or number. 剖析 `text`,它可以只是一個字串或數字。
    public init?(json text: String) {
        guard case .array(let values)? = try? JSONDecoder().decode(JSONValue.self, from: Data("[\(text)]".utf8)),
            values.count == 1
        else { return nil }
        self = values[0]
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let members) = self { members[key] } else { nil }
    }

    public var string: String? { if case .string(let value) = self { value } else { nil } }
    public var int: Int? { if case .int(let value) = self { value } else { nil } }
    public var array: [JSONValue]? { if case .array(let value) = self { value } else { nil } }

    /// `text` as a JSON (and JavaScript) string literal. 以 JSON(與 JavaScript)字串常值表示的 `text`。
    public static func literal(_ text: String) -> String {
        guard let data = try? JSONEncoder().encode([text]) else { return "\"\"" }
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }

    var any: Any {
        switch self {
            case .null: return NSNull()
            #if canImport(ObjectiveC)
                case .bool(let value): return NSNumber(value: value)
                case .int(let value): return NSNumber(value: value)
                case .double(let value): return NSNumber(value: value)
            #else
                case .bool(let value): return value
                case .int(let value): return value
                case .double(let value): return value
            #endif
            case .string(let value): return value
            case .array(let values): return values.map(\.any)
            case .object(let members): return members.mapValues(\.any)
        }
    }
}
