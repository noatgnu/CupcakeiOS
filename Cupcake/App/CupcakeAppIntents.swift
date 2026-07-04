#if os(iOS)
import AppIntents
import Foundation

enum PendingBenchShortcutStore {
    static let commandKey = "cupcakePendingBenchShortcutCommand"

    static func enqueue(_ commandText: String) {
        UserDefaults.standard.set(commandText, forKey: commandKey)
    }

    static func consume() -> String? {
        let value = UserDefaults.standard.string(forKey: commandKey)
        if value != nil {
            UserDefaults.standard.removeObject(forKey: commandKey)
        }
        return value
    }
}

struct StartCupcakeTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Cupcake Timer"
    static let description = IntentDescription("Queues a start timer command for the active Bench Mode step.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        PendingBenchShortcutStore.enqueue("Start timer")
        return .result(dialog: "Starting Cupcake step timer.")
    }
}

struct LogCupcakeNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Cupcake Note"
    static let description = IntentDescription("Queues a bench note for the active protocol step.")
    static let openAppWhenRun = true

    @Parameter(title: "Note")
    var note: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        PendingBenchShortcutStore.enqueue("Note: \(note)")
        return .result(dialog: "Logged note to Cupcake.")
    }
}

struct DeductCupcakeReagentIntent: AppIntent {
    static let title: LocalizedStringResource = "Reserve Cupcake Reagent"
    static let description = IntentDescription("Queues a reagent reservation in Cupcake Bench Mode.")
    static let openAppWhenRun = true

    @Parameter(title: "Quantity")
    var quantity: Double

    @Parameter(title: "Unit")
    var unit: String

    @Parameter(title: "Reagent")
    var reagent: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        PendingBenchShortcutStore.enqueue("Used \(quantity) \(unit) of \(reagent)")
        return .result(dialog: "Queued reagent reservation for confirmation in Cupcake.")
    }
}

struct CupcakeAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartCupcakeTimerIntent(),
            phrases: [
                "Start timer in \(.applicationName)",
                "Start \(.applicationName) timer",
            ],
            shortTitle: "Start Timer",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: LogCupcakeNoteIntent(),
            phrases: [
                "Log note in \(.applicationName)",
                "Add \(.applicationName) note",
            ],
            shortTitle: "Log Note",
            systemImageName: "note.text.badge.plus"
        )
        AppShortcut(
            intent: DeductCupcakeReagentIntent(),
            phrases: [
                "Reserve reagent in \(.applicationName)",
                "Use reagent in \(.applicationName)",
            ],
            shortTitle: "Reserve Reagent",
            systemImageName: "flask"
        )
    }
}
#endif
