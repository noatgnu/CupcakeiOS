import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ExplorerList<EmptyContent: View, RowContent: View>: View {
    let isEmpty: Bool
    var accessibilityIdentifier: String?
    var accessibilityLabel: String?
    @ViewBuilder let emptyContent: () -> EmptyContent
    @ViewBuilder let rows: () -> RowContent

    init(
        isEmpty: Bool,
        accessibilityIdentifier: String? = nil,
        accessibilityLabel: String? = nil,
        @ViewBuilder emptyContent: @escaping () -> EmptyContent,
        @ViewBuilder rows: @escaping () -> RowContent
    ) {
        self.isEmpty = isEmpty
        self.accessibilityIdentifier = accessibilityIdentifier
        self.accessibilityLabel = accessibilityLabel
        self.emptyContent = emptyContent
        self.rows = rows
    }

    init(
        isEmpty: Bool,
        emptyTitle: String,
        emptySystemImage: String,
        emptyMessage: String,
        accessibilityIdentifier: String? = nil,
        accessibilityLabel: String? = nil,
        @ViewBuilder rows: @escaping () -> RowContent
    ) where EmptyContent == ExplorerEmptyState {
        self.isEmpty = isEmpty
        self.accessibilityIdentifier = accessibilityIdentifier
        self.accessibilityLabel = accessibilityLabel
        self.emptyContent = {
            ExplorerEmptyState(title: emptyTitle, systemImage: emptySystemImage, message: emptyMessage)
        }
        self.rows = rows
    }

    var body: some View {
        List {
            if isEmpty {
                emptyContent()
                    .listRowSeparator(.hidden)
                    .frame(maxWidth: .infinity)
            } else {
                rows()
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
        .modifier(ListContainerAccessibilityLabel(label: accessibilityLabel))
        .contentMargins(.top, 12, for: .scrollContent)
    }
}

struct SelectableExplorerList<SelectionValue: Hashable, EmptyContent: View, RowContent: View>: View {
    let selection: Binding<SelectionValue?>
    let isEmpty: Bool
    var accessibilityLabel: String?
    @ViewBuilder let emptyContent: () -> EmptyContent
    @ViewBuilder let rows: () -> RowContent

    init(
        selection: Binding<SelectionValue?>,
        isEmpty: Bool,
        emptyTitle: String,
        emptySystemImage: String,
        emptyMessage: String,
        accessibilityLabel: String? = nil,
        @ViewBuilder rows: @escaping () -> RowContent
    ) where EmptyContent == ExplorerEmptyState {
        self.selection = selection
        self.isEmpty = isEmpty
        self.accessibilityLabel = accessibilityLabel
        self.emptyContent = {
            ExplorerEmptyState(title: emptyTitle, systemImage: emptySystemImage, message: emptyMessage)
        }
        self.rows = rows
    }

    var body: some View {
        List(selection: selection) {
            if isEmpty {
                emptyContent()
                    .listRowSeparator(.hidden)
                    .frame(maxWidth: .infinity)
            } else {
                rows()
            }
        }
        .listStyle(.plain)
        .modifier(ListContainerAccessibilityLabel(label: accessibilityLabel))
        .contentMargins(.top, 12, for: .scrollContent)
    }
}

struct ExplorerEmptyState: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        #if os(iOS)
        ContentUnavailableView(
            title,
            systemImage: systemImage,
            description: Text(message).foregroundStyle(Color(uiColor: .label))
        )
        #else
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Text(message)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        #endif
    }
}

struct ListContainerAccessibilityLabel: ViewModifier {
    let label: String?

    func body(content: Content) -> some View {
        #if os(macOS)
        if let label {
            content.accessibilityLabel(Text(label))
        } else {
            content
        }
        #else
        content
        #endif
    }
}
