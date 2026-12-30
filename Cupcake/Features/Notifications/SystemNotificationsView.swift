import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct SystemNotificationsView: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case unread = "Unread"
        var id: String { rawValue }
    }

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissWindow) private var dismissWindow

    @State private var notifications: [SystemNotificationDTO] = []
    @State private var filter: Filter = .all
    @State private var isLoading = false
    @State private var isUnavailable = false
    @State private var isMarkingAll = false
    @State private var errorMessage: String?

    private static let explanation = "Maintenance, booking and reagent alerts from the server. Messages from other people aren't shown."

    private var visibleNotifications: [SystemNotificationDTO] {
        filter == .unread ? notifications.filter { !$0.isRead } : notifications
    }

    private var unreadCount: Int {
        notifications.filter { !$0.isRead }.count
    }

    var body: some View {
        content
            .navigationTitle("Notifications")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if !PlatformWindowPreference.prefersSeparateWindow {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("doneButton_system-notifications")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await markAllRead() }
                    } label: {
                        if isMarkingAll {
                            ProgressView()
                        } else {
                            Text("Mark All Read")
                        }
                    }
                    .disabled(unreadCount == 0 || isMarkingAll)
                    .accessibilityIdentifier("markAllNotificationsReadButton")
                }
            }
            .closableWindowToolbar(id: "system-notifications")
            .task { await load() }
            .refreshable { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if isUnavailable {
            ContentUnavailableView(
                "Notifications Unavailable",
                systemImage: "bell.slash",
                description: Text("This server doesn't have notifications turned on.")
            )
            .accessibilityIdentifier("notificationsUnavailable")
        } else {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityIdentifier("notificationFilterPicker")
                    #if os(macOS)
                    Text(Self.explanation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    #endif
                } footer: {
                    #if !os(macOS)
                    Text(Self.explanation)
                    #endif
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("notificationsError")
                }
                Section {
                    if visibleNotifications.isEmpty {
                        if isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .accessibilityIdentifier("notificationsLoading")
                        } else {
                            Text(filter == .unread ? "No unread notifications." : "No notifications yet.")
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("notificationsEmptyState")
                        }
                    }
                    ForEach(visibleNotifications) { notification in
                        row(for: notification)
                    }
                }
            }
        }
    }

    private func row(for notification: SystemNotificationDTO) -> some View {
        Button {
            Task { await open(notification) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol(for: notification))
                    .foregroundStyle(tint(for: notification))
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(notification.title)
                        .fontWeight(notification.isRead ? .regular : .semibold)
                        .foregroundStyle(.primary)
                    Text(notification.message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                    HStack(spacing: 6) {
                        if let date = notification.createdDate {
                            Text(date.formatted(.relative(presentation: .named)))
                        }
                        if notification.target != nil {
                            Text("·")
                            Text(notification.target.map(openLabel) ?? "")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !notification.isRead {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .padding(.top, 6)
                        .accessibilityLabel("Unread")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notificationRow_\(notification.title)")
        .contextMenu {
            if !notification.isRead {
                Button("Mark as Read") { Task { await markRead(notification) } }
            }
        }
        .swipeActions(edge: .trailing) {
            if !notification.isRead {
                Button("Read") { Task { await markRead(notification) } }
                    .tint(.accentColor)
            }
        }
    }

    private func openLabel(_ target: SystemNotificationTarget) -> String {
        switch target {
        case .instrument: "Opens the instrument"
        case .storedReagent: "Opens the reagent"
        }
    }

    private func symbol(for notification: SystemNotificationDTO) -> String {
        switch notification.notificationType {
        case "maintenance": "wrench.and.screwdriver"
        case "inventory": "shippingbox"
        case "billing": "creditcard"
        case "project": "folder"
        case "protocol": "list.bullet.clipboard"
        case "document": "doc"
        default: "bell"
        }
    }

    private func tint(for notification: SystemNotificationDTO) -> Color {
        switch notification.priority {
        case "urgent": .red
        case "high": .orange
        default: .accentColor
        }
    }

    private func load() async {
        guard let service = appSession.makeSystemNotificationService() else {
            isUnavailable = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            notifications = try await service.fetch()
            errorMessage = nil
            isUnavailable = false
            appSession.noteSystemNotificationsChanged(unreadCount: unreadCount)
        } catch SystemNotificationError.unavailable {
            isUnavailable = true
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func markRead(_ notification: SystemNotificationDTO) async {
        guard !notification.isRead, let service = appSession.makeSystemNotificationService() else { return }
        do {
            try await service.markRead(id: notification.id)
            replace(notification.markedRead())
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func markAllRead() async {
        guard let service = appSession.makeSystemNotificationService() else { return }
        isMarkingAll = true
        defer { isMarkingAll = false }
        do {
            try await service.markAllRead(notifications)
            notifications = notifications.map { $0.isRead ? $0 : $0.markedRead() }
            appSession.noteSystemNotificationsChanged(unreadCount: 0)
        } catch {
            errorMessage = error.userFacingMessage
            await load()
        }
    }

    private func open(_ notification: SystemNotificationDTO) async {
        await markRead(notification)
        guard let target = notification.target else { return }
        switch target {
        case .instrument(let serverID):
            appSession.routeInventoryDeepLink(.instrument(serverID: serverID))
        case .storedReagent(let serverID):
            appSession.routeInventoryDeepLink(.storedReagent(serverID: serverID, storageObjectServerID: nil))
        }
        if PlatformWindowPreference.prefersSeparateWindow {
            dismissWindow()
        } else {
            dismiss()
        }
    }

    private func replace(_ updated: SystemNotificationDTO) {
        notifications = notifications.map { $0.id == updated.id ? updated : $0 }
        appSession.noteSystemNotificationsChanged(unreadCount: unreadCount)
    }
}
