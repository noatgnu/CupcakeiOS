import SwiftUI

struct SessionCommandActions {
    var showProtocol: (() -> Void)?
    var showNotes: (() -> Void)?
    var toggleNotebook: (() -> Void)?
    var toggleHideScratched: (() -> Void)?
    var openBenchMode: (() -> Void)?
    var openViewOptions: (() -> Void)?
}

extension FocusedValues {
    @Entry var sessionCommandActions: SessionCommandActions?
}

struct SessionCommands: Commands {
    @FocusedValue(\.sessionCommandActions) private var actions

    var body: some Commands {
        CommandMenu("Session") {
            commandButton("Show Protocol", action: actions?.showProtocol)
                .keyboardShortcut("1", modifiers: .command)
            commandButton("Show Notes", action: actions?.showNotes)
                .keyboardShortcut("2", modifiers: .command)
            Divider()
            commandButton("Toggle Notebook View", action: actions?.toggleNotebook)
                .keyboardShortcut("b", modifiers: [.command, .shift])
            commandButton("Toggle Hide Scratched", action: actions?.toggleHideScratched)
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Divider()
            commandButton("Bench Mode", action: actions?.openBenchMode)
                .keyboardShortcut("m", modifiers: [.command, .shift])
            #if os(iOS)
            commandButton("View Options", action: actions?.openViewOptions)
                .keyboardShortcut("v", modifiers: [.command, .option])
            #endif
        }
    }

    private func commandButton(_ title: String, action: (() -> Void)?) -> some View {
        Button(title) { action?() }
            .disabled(action == nil)
    }
}
