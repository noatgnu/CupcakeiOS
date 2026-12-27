#if os(macOS)
import AppKit
import SwiftUI

struct MetadataSpreadsheetCommands: Commands {
    @FocusedValue(\.metadataSpreadsheetActions) private var actions

    private func isTextInputActive() -> Bool {
        NSApp.keyWindow?.firstResponder is NSTextView
    }

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button(actions?.undoLabel.map { "Undo \($0)" } ?? "Undo") {
                if !isTextInputActive(), let actions {
                    if actions.canUndo {
                        actions.undo()
                    }
                } else {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                }
            }
            .keyboardShortcut("z", modifiers: .command)

            Button(actions?.redoLabel.map { "Redo \($0)" } ?? "Redo") {
                if !isTextInputActive(), let actions {
                    if actions.canRedo {
                        actions.redo()
                    }
                } else {
                    NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("x", modifiers: .command)

            Button("Copy") {
                if !isTextInputActive(), let actions {
                    actions.copyTSV()
                } else {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                }
            }
            .keyboardShortcut("c", modifiers: .command)

            Button("Paste") {
                if !isTextInputActive(), let actions, actions.canEdit {
                    actions.pasteTSV()
                } else {
                    NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                }
            }
            .keyboardShortcut("v", modifiers: .command)

            Button("Delete") {
                if !isTextInputActive(), let actions, actions.canEdit, actions.hasSelection {
                    actions.clearRange()
                } else {
                    NSApp.sendAction(#selector(NSText.delete(_:)), to: nil, from: nil)
                }
            }

            Button("Select All") {
                if !isTextInputActive(), let actions {
                    actions.selectAll()
                } else {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                }
            }
            .keyboardShortcut("a", modifiers: .command)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Fill Down") {
                actions?.fillDown()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(!(actions?.canEdit == true && actions?.hasSelection == true))

            Button("Find & Replace…") {
                actions?.openFindReplace()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(!(actions?.canEdit == true))
        }
    }
}
#endif
