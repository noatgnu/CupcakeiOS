import CupcakeModels
import SwiftUI

struct DictationTermsSheet: View {
    let protocolModel: CachedProtocol

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                DictationTermsSection(
                    parent: .protocolModel(protocolModel),
                    footer: "Shared with everyone who can open this protocol and used first when dictating notes in its sessions. Specialist words from the steps and reagents are added automatically."
                )
            }
            .formStyle(.grouped)
            .navigationTitle("Dictation Terms")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("dictationTermsDoneButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 360)
        #endif
    }
}
