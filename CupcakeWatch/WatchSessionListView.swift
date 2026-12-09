import CupcakeWatchShared
import SwiftUI

struct WatchSessionListView: View {
    let store: WatchBenchStore

    @State private var navigationPath: [UUID] = []
    @State private var didApplyPreviewRoute = false

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(store.isPhoneReachable ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(store.isPhoneReachable ? "iPhone Connected" : "Offline Standalone")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if !store.pendingActions.isEmpty {
                            Label("\(store.pendingActions.count) action\(store.pendingActions.count == 1 ? "" : "s") queued", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        if let lastSyncedAt = store.lastSyncedAt {
                            Text("Cached \(lastSyncedAt.formatted(date: .omitted, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let sessions = store.snapshot?.sessions, !sessions.isEmpty {
                    Section(store.snapshot?.instanceLabel ?? "Sessions") {
                        ForEach(sessions) { session in
                            NavigationLink(value: session.sessionClientID) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 4) {
                                        if session.isPinned {
                                            Image(systemName: "pin.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.tint)
                                        }
                                        Text(session.name)
                                            .font(.headline)
                                            .lineLimit(2)
                                    }
                                    Text("Step \(min(session.activeStepIndex + 1, max(session.steps.count, 1))) of \(max(session.steps.count, 1))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("No Cached Sessions", systemImage: "applewatch")
                                .font(.headline)
                            Text("Open Bench Mode or tap Pin to Apple Watch on your iPhone to cache up to 4 active sessions for offline bench use.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Cupcake")
            .navigationDestination(for: UUID.self) { sessionID in
                WatchBenchStepView(store: store, sessionClientID: sessionID)
            }
            .onAppear {
                guard !didApplyPreviewRoute else { return }
                didApplyPreviewRoute = true
                let env = ProcessInfo.processInfo.environment
                guard env["CUPCAKE_WATCH_PREVIEW_SNAPSHOT"] == "1",
                      let screen = env["CUPCAKE_WATCH_PREVIEW_SCREEN"],
                      screen != "sessions",
                      let firstID = store.snapshot?.sessions.first?.sessionClientID else {
                    return
                }
                navigationPath = [firstID]
            }
            .onOpenURL { url in
                guard url.scheme == WatchBenchWireKeys.deepLinkScheme,
                      url.host == "session",
                      let rawID = url.pathComponents.dropFirst().first,
                      let sessionID = UUID(uuidString: rawID),
                      store.session(for: sessionID) != nil else {
                    return
                }
                navigationPath = [sessionID]
            }
        }
    }
}
