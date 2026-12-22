/// What was asked of a device service of the operating system, and what it
/// answered: the evidence behind "unavailable", "denied" or a success.
/// 向作業系統的裝置服務問了什麼、它回答了什麼：「unavailable」、「denied」或成功背後的證據。
public struct DeviceServiceReport: Equatable, Sendable, CustomStringConvertible {
    /// The service, e.g. "CLLocationManager". 服務。
    public var service: String
    /// The call made, with its argument. 所做的呼叫與其引數。
    public var call: String
    /// What the system answered. 系統的回答。
    public var answer: String

    public init(service: String, call: String, answer: String) {
        self.service = service
        self.call = call
        self.answer = answer
    }

    public var description: String {
        "\(service): \(call) -> \(answer)"
    }
}
