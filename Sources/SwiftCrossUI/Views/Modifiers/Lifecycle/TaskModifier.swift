extension View {
    /// Starts a task before a view appears (but after ``View/body`` has been
    /// accessed), and cancels the task when the view disappears. Additionally,
    /// if `id` changes the current task is cancelled and a new one is started.
    ///
    /// This variant of `task` can be useful when the lifetime of the task
    /// must be linked to a value with a potentially shorter lifetime than the
    /// view.
    ///
    /// - Parameters:
    ///   - id: The ID of the task.
    ///   - priority: The priority of the task.
    ///   - action: The action to perform within the task.
    public nonisolated func task<Id: Equatable>(
        id: Id,
        priority: TaskPriority = .userInitiated,
        _ action: @escaping () async -> Void
    ) -> some View {
        TaskModifier(
            id: id,
            content: TupleView1(self),
            priority: priority,
            action: action
        )
    }

    /// Starts a task before a view appears (but after ``View/body`` has been
    /// accessed), and cancels the task when the view disappears.
    ///
    /// - Parameters:
    ///   - priority: The priority of the task.
    ///   - action: The action to perform within the task.
    public nonisolated func task(
        priority: TaskPriority = .userInitiated,
        _ action: @escaping () async -> Void
    ) -> some View {
        TaskModifier(
            id: 0,
            content: TupleView1(self),
            priority: priority,
            action: action
        )
    }
}

struct TaskModifier<Id: Equatable, Content: View> {
    @State var task: Task<(), any Error>? = nil
    /// In a box, so writing it asks for no update. / 放在 box 裡，寫入時不要求更新。
    @State var stopped = TaskStopped()

    /// Counts the returns to a page that was kept; each starts the task again.
    /// 計算回到被保留頁面的次數；每次都重新開始任務。
    @State var returns = 0

    var id: Id
    var content: Content
    var priority: TaskPriority
    var action: () async -> Void
}

extension TaskModifier: View {
    var body: some View {
        content.onChange(of: TaskRun(id: id, returns: returns), initial: true) {
            // On a page the user has left, the task waits for the page. / 使用者已離開的頁面上，任務等頁面回來。
            guard !stopped.value else { return }
            task?.cancel()
            task = Task(priority: priority) {
                await action()
            }
        }.onAppear {
            // Back on screen with its node kept (`ViewAppearance`). / 節點保留、回到畫面上。
            guard stopped.value else { return }
            stopped.value = false
            returns += 1
        }.onDisappear {
            stopped.value = true
            task?.cancel()
        }
    }
}

/// What a task belongs to: when this changes, a new one starts.
/// 任務所屬的對象：它改變時就開始新的任務。
struct TaskRun<Id: Equatable>: Equatable {
    var id: Id
    var returns: Int
}

@MainActor
final class TaskStopped {
    var value = false
    nonisolated init() {}
}
