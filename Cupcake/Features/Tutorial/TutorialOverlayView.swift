import SwiftUI

struct TutorialAnchorPreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct TutorialAnchorModifier: ViewModifier {
    let id: String
    let setAccessibilityIdentifier: Bool

    func body(content: Content) -> some View {
        let anchored = content.background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: TutorialAnchorPreferenceKey.self,
                    value: id.isEmpty ? [:] : [id: proxy.frame(in: .global)]
                )
            }
        )
        if setAccessibilityIdentifier && !id.isEmpty {
            anchored.accessibilityIdentifier(id)
        } else {
            anchored
        }
    }
}

private struct TutorialScreenModifier: ViewModifier {
    @Environment(AppSession.self) private var appSession
    let screen: String?
    @State private var registeredScreen: String?

    func body(content: Content) -> some View {
        content
            .onAppear {
                updateRegistration(to: screen)
            }
            .onChange(of: screen) { _, newValue in
                updateRegistration(to: newValue)
            }
            .onDisappear {
                updateRegistration(to: nil)
            }
    }

    private func updateRegistration(to next: String?) {
        guard registeredScreen != next else { return }
        if let previous = registeredScreen {
            appSession.tutorialEngine.setScreenVisible(previous, isVisible: false)
        }
        registeredScreen = next
        if let next {
            appSession.tutorialEngine.setScreenVisible(next, isVisible: true)
        }
    }
}

private struct TutorialOverlayHostModifier: ViewModifier {
    @Environment(AppSession.self) private var appSession
    let showsCompletionDialog: Bool
    let isBenchModeHost: Bool
    let onRequestExitConfirm: () -> Void
    @State private var localAnchors: [String: CGRect] = [:]

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(TutorialAnchorPreferenceKey.self) { frames in
                localAnchors = frames
                appSession.tutorialEngine.updateAnchors(frames)
            }
            .overlay {
                TutorialOverlayView(
                    anchorFrames: localAnchors,
                    showsCompletionDialog: showsCompletionDialog,
                    isBenchModeHost: isBenchModeHost,
                    onRequestExitConfirm: onRequestExitConfirm
                )
            }
    }
}

extension View {
    func tutorialAnchor(_ id: String, setAccessibilityIdentifier: Bool = true) -> some View {
        modifier(TutorialAnchorModifier(id: id, setAccessibilityIdentifier: setAccessibilityIdentifier))
    }

    func tutorialScreen(_ screen: String?) -> some View {
        modifier(TutorialScreenModifier(screen: screen))
    }

    func tutorialOverlayHost(
        showsCompletionDialog: Bool = true,
        isBenchModeHost: Bool = false,
        onRequestExitConfirm: @escaping () -> Void = {}
    ) -> some View {
        modifier(
            TutorialOverlayHostModifier(
                showsCompletionDialog: showsCompletionDialog,
                isBenchModeHost: isBenchModeHost,
                onRequestExitConfirm: onRequestExitConfirm
            )
        )
    }
}

struct TutorialOverlayView: View {
    @Environment(AppSession.self) private var appSession
    let anchorFrames: [String: CGRect]
    let showsCompletionDialog: Bool
    let isBenchModeHost: Bool
    let onRequestExitConfirm: () -> Void
    @State private var errorMessage: String?
    @AccessibilityFocusState private var isCompletionTitleFocused: Bool

    private var engine: TutorialEngine {
        appSession.tutorialEngine
    }

    private var isSuppressedByBenchMode: Bool {
        !isBenchModeHost && engine.visibleScreens.contains { $0.hasPrefix("benchMode:") }
    }

    var body: some View {
        GeometryReader { geometry in
            let overlayOrigin = geometry.frame(in: .global).origin
            ZStack {
                if !isSuppressedByBenchMode,
                   appSession.isTutorialNotebook,
                   engine.isShowingOverlay,
                   let tutorial = engine.activeTutorial,
                   let step = engine.currentStep {
                    let targetGlobal = step.resolvedAnchor.flatMap { anchorFrames[$0] }
                    let validFrame = targetGlobal
                        .flatMap { rect -> CGRect? in
                            guard rect.width > 0, rect.height > 0 else { return nil }
                            #if os(iOS)
                            if rect.minX <= 2 && rect.minY <= 2 {
                                return nil
                            }
                            #endif
                            return rect
                        }
                        .map { $0.offsetBy(dx: -overlayOrigin.x, dy: -overlayOrigin.y) }
                    if let frame = validFrame {
                        let expanded = frame.insetBy(dx: -4, dy: -4)
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.accentColor, lineWidth: 3)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.accentColor.opacity(0.12))
                            )
                            .frame(width: expanded.width, height: expanded.height)
                            .position(x: expanded.midX, y: expanded.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }

                    let placeAtTop = validFrame.map { $0.midY > geometry.size.height * 0.55 } ?? false
                    VStack {
                        if !placeAtTop {
                            Spacer()
                        }
                        calloutCard(tutorial: tutorial, step: step)
                            .padding(.horizontal, 16)
                            .padding(.top, placeAtTop ? max(0, 64 - geometry.safeAreaInsets.top) : 0)
                            .padding(.bottom, placeAtTop ? 0 : (appSession.isShowingPushedDetail ? 20 : 108))
                        if placeAtTop {
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if !isSuppressedByBenchMode,
                   showsCompletionDialog,
                   appSession.isTutorialNotebook,
                   let finished = engine.completedDialogTutorial {
                    completionModal(for: finished)
                }
            }
        }
        .onChange(of: engine.currentStep?.id) { _, _ in
            if !isSuppressedByBenchMode,
               appSession.isTutorialNotebook,
               engine.isShowingOverlay,
               let step = engine.currentStep {
                AccessibilityNotification.Announcement("\(step.title). \(step.resolvedBody)").post()
            }
        }
        .onChange(of: engine.completedDialogTutorial?.id) { _, newID in
            if newID != nil {
                isCompletionTitleFocused = true
            }
        }
        .alert(
            "Tutorial Error",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var calloutSurfaceColor: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    private func calloutCard(tutorial: TutorialDefinition, step: TutorialStep) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(tutorial.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text("Step \(engine.currentStepIndex + 1) of \(tutorial.steps.count)")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: true, vertical: true)
                    .accessibilityIdentifier("tutorialStepCounter")
            }

            Text(step.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tutorialStepTitle")

            Text(step.resolvedBody)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tutorialStepBody")

            HStack(spacing: 12) {
                Button {
                    engine.goBack()
                } label: {
                    Text("Back")
                        .fixedSize()
                        #if os(iOS)
                        .frame(minWidth: 44, minHeight: 44)
                        #endif
                        .contentShape(Rectangle())
                }
                .disabled(engine.currentStepIndex == 0)
                .accessibilityIdentifier("tutorialBackButton")

                Spacer()

                if step.completion == .manual {
                    Button {
                        engine.completeManualStep()
                    } label: {
                        Text(engine.currentStepIndex + 1 == tutorial.steps.count ? "Finish" : "Next")
                            .fixedSize()
                            #if os(iOS)
                            .padding(.horizontal, 8)
                            .frame(minWidth: 44, minHeight: 36)
                            #endif
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("tutorialNextButton")
                } else {
                    Button {
                        engine.skipStep()
                    } label: {
                        Text("Skip step")
                            .fixedSize()
                            #if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
                            #endif
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("tutorialSkipButton")
                }

                Button {
                    onRequestExitConfirm()
                } label: {
                    Text("Exit")
                        .fixedSize()
                        #if os(iOS)
                        .frame(minWidth: 44, minHeight: 44)
                        #endif
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("tutorialExitButton")
            }
            .font(.subheadline.weight(.medium))
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: 460, alignment: .leading)
        .background(calloutSurfaceColor, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tutorialCalloutCard")
    }

    private func completionModal(for finished: TutorialDefinition) -> some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 14) {
                Text("Tutorial complete")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isCompletionTitleFocused)
                    .accessibilityIdentifier("tutorialCompleteTitle")

                Text("You finished \"\(finished.title)\". What would you like to do next?")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 10) {
                    if let next = engine.nextUncompletedTutorial {
                        Button {
                            Task {
                                do {
                                    try await engine.finishStartNextTutorial(appSession: appSession)
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        } label: {
                            Text("Start next tutorial: \(next.title)")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("tutorialFinishStartNextButton")
                    }

                    Button {
                        engine.finishKeepExploring()
                    } label: {
                        Text("Keep exploring")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("tutorialFinishKeepExploringButton")

                    Button {
                        Task {
                            await engine.finishBackToNotebook(appSession: appSession)
                        }
                    } label: {
                        Text("Back to my notebook")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("tutorialFinishBackToNotebookButton")
                }
            }
            .padding(20)
            .frame(maxWidth: 400, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(.separator, lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("tutorialCompleteDialog")
        }
    }
}
