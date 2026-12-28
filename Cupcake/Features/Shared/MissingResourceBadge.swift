import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct MissingResourceBadge: View {
    let kind: String
    var name: String? = nil
    var detail: String? = nil
    var lookups: [(type: String, id: Int64)] = []

    @Environment(AppSession.self) private var appSession
    @State private var isShowingExplanation = false
    @State private var deletions: [DeletedResourceDTO] = []

    private var title: String {
        if let name, !name.isEmpty {
            return "\(name) · Missing"
        }
        return "Missing \(kind.lowercased())"
    }

    private var explanation: String {
        detail ?? "This \(kind.lowercased()) is no longer available to you. It may have been deleted, or you may no longer have access to it."
    }

    var body: some View {
        Button {
            isShowingExplanation = true
        } label: {
            Label {
                HStack(spacing: 4) {
                    if let name, !name.isEmpty {
                        Text(name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text("· Missing")
                            .lineLimit(1)
                            .fixedSize()
                    } else {
                        Text(title)
                            .lineLimit(1)
                    }
                }
            } icon: {
                Image(systemName: "questionmark.square.dashed")
            }
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint("Shows why this \(kind.lowercased()) is missing")
        .accessibilityIdentifier("missingResourceBadge")
        .popover(isPresented: $isShowingExplanation) {
            VStack(alignment: .leading, spacing: 8) {
                if let name, !name.isEmpty {
                    Text(name)
                        .font(.headline)
                }
                ForEach(Array(deletions.enumerated()), id: \.offset) { _, deletion in
                    Text(Self.deletionSentence(deletion))
                        .font(.callout.weight(.medium))
                }
                if deletions.count < max(lookups.count, 1) {
                    Text(explanation)
                        .font(.callout)
                        .foregroundStyle(deletions.isEmpty ? .primary : .secondary)
                }
            }
            .padding()
            .frame(idealWidth: 280)
            .fixedSize(horizontal: false, vertical: true)
            .presentationCompactAdaptation(.popover)
            .task { await loadDeletions() }
        }
    }

    private func loadDeletions() async {
        guard deletions.isEmpty, !lookups.isEmpty, let service = appSession.activeBackupReplayService() else { return }
        deletions = (try? await service.lookupDeletedResources(lookups)) ?? []
    }

    static func deletionSentence(_ deletion: DeletedResourceDTO) -> String {
        let date = deletion.deletedDate.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "an unknown date"
        let who = deletion.deletedBy.map { " by \($0)" } ?? ""
        return "Deleted on \(date)\(who)."
    }
}
