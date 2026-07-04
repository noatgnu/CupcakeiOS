import SwiftUI
#if os(iOS)
import UIKit
#endif

extension EnvironmentValues {
    @Entry var explorerTopBanner: AnyView? = nil
}

struct TwoPanelExplorerView<SidebarHeader: View, Sidebar: View, Detail: View>: View {
    @Binding var pathStack: [BreadcrumbSegment]
    let pushesDetailOnCompact: Bool
    let sidebarHeader: () -> SidebarHeader
    let sidebar: () -> Sidebar
    let detail: () -> Detail

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.explorerTopBanner) private var topBanner
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var navigationPath = NavigationPath()

    init(
        pathStack: Binding<[BreadcrumbSegment]>,
        pushesDetailOnCompact: Bool = false,
        @ViewBuilder sidebar: @escaping () -> Sidebar,
        @ViewBuilder detail: @escaping () -> Detail,
        @ViewBuilder sidebarHeader: @escaping () -> SidebarHeader = { EmptyView() }
    ) {
        self._pathStack = pathStack
        self.pushesDetailOnCompact = pushesDetailOnCompact
        self.sidebar = sidebar
        self.detail = detail
        self.sidebarHeader = sidebarHeader
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                compactBody
                    .transition(.opacity)
            } else {
                regularBody
                    .transition(.opacity)
            }
        }
        .animation(.default, value: horizontalSizeClass)
    }

    private var regularBody: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            VStack(spacing: 0) {
                sectionTitle
                sidebarHeader()
                sidebar()
            }
            .toolbar(removing: .title)
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
            .environment(\.explorerTopBanner, nil)
        } detail: {
            NavigationStack {
                detail()
                    .toolbar(removing: .title)
                    .toolbar {
                        if #available(macOS 26.0, iOS 26.0, *) {
                            ToolbarItem(placement: .navigation) {
                                BreadcrumbBar(segments: pathStack, onGoBack: goBack, onSelect: goToSegment)
                            }
                            .sharedBackgroundVisibility(.hidden)
                        } else {
                            ToolbarItem(placement: .navigation) {
                                BreadcrumbBar(segments: pathStack, onGoBack: goBack, onSelect: goToSegment)
                            }
                        }
                    }
            }
            .environment(\.explorerTopBanner, nil)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let topBanner {
                    topBanner
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder
    private var sectionTitle: some View {
        #if os(macOS)
        EmptyView()
        #elseif os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            Text(pathStack.first?.name ?? "")
                .font(.largeTitle.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, -16)
                .padding(.bottom, 4)
        } else {
            EmptyView()
        }
        #else
        EmptyView()
        #endif
    }

    private var compactBody: some View {
        NavigationStack(path: $navigationPath) {
            compactSidebarPage
                .navigationDestination(for: BreadcrumbSegment.self) { _ in
                    if pushesDetailOnCompact {
                        detail()
                    } else {
                        compactPage
                    }
                }
        }
        .onAppear { syncNavigationPath() }
        .onChange(of: pathStack) { syncNavigationPath() }
        .onChange(of: navigationPath) { _, newPath in
            if newPath.count < pathStack.count - 1 {
                pathStack = Array(pathStack.prefix(newPath.count + 1))
            }
        }
    }

    private func syncNavigationPath() {
        var path = NavigationPath()
        for segment in pathStack.dropFirst() {
            path.append(segment)
        }
        navigationPath = path
    }

    private var compactSidebarPage: some View {
        VStack(spacing: 0) {
            sectionTitle
            sidebarHeader()
            sidebar()
            if !pushesDetailOnCompact {
                Divider()
                detail()
            }
        }
        .toolbar(removing: .title)
    }

    private var compactPage: some View {
        VStack(spacing: 0) {
            sectionTitle
            sidebarHeader()
            sidebar()
            Divider()
            detail()
        }
        .toolbar(removing: .title)
    }

    private func goBack() {
        guard pathStack.count > 1 else { return }
        pathStack.removeLast()
    }

    private func goToSegment(_ index: Int) {
        guard index < pathStack.count else { return }
        pathStack = Array(pathStack.prefix(index + 1))
    }
}
