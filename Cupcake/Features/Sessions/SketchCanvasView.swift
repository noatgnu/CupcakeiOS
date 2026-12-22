import CupcakeModels
import CupcakeTranscription
import SwiftUI

@Observable
final class SketchEditorModel {
    private(set) var strokes: [SketchStroke] = []
    private(set) var currentPoints: [SketchPoint] = []
    var selectedColor = "#000000"
    var selectedWidth: Double = 4
    var isErasing = false

    var isEmpty: Bool { strokes.isEmpty }

    func appendPoint(_ point: CGPoint) {
        currentPoints.append(SketchPoint(x: point.x, y: point.y))
    }

    func endStroke() {
        if currentPoints.count > 1 {
            strokes.append(SketchStroke(points: currentPoints, color: isErasing ? "eraser" : selectedColor, width: selectedWidth))
        }
        currentPoints = []
    }

    func selectColor(_ hex: String) {
        selectedColor = hex
        isErasing = false
    }

    func toggleEraser() {
        isErasing.toggle()
    }

    func clear() {
        strokes = []
    }

    func undo() {
        _ = strokes.popLast()
    }

    func buildSketchData(size: CGSize) -> SketchData {
        SketchData(
            width: size.width,
            height: size.height,
            strokes: strokes,
            backgroundColor: "#ffffff",
            timestamp: Date().timeIntervalSince1970 * 1000
        )
    }

    func encode(size: CGSize) -> Data? {
        try? JSONEncoder().encode(buildSketchData(size: size))
    }
}

struct SketchCanvasView: View {
    let onSave: (Data) -> Void
    let onCancel: () -> Void

    @State private var model = SketchEditorModel()
    @State private var canvasSize: CGSize = .zero
    @State private var isConfirmingClear = false
    @State private var gameControllerTrigger = BenchGameControllerTrigger()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @AppStorage(BenchInputKeys.configData) private var benchInputConfigData = Data()
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false

    private var benchInputConfig: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: benchInputConfigData)
    }

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var minTapTarget: CGFloat {
        AccessibleTapTargetMetrics.minimumDimension(largerTargets: largerTapTargets)
    }

    private let colors: [(hex: String, name: String)] = [
        ("#000000", "Black"),
        ("#FF0000", "Red"),
        ("#00FF00", "Green"),
        ("#0000FF", "Blue"),
        ("#FFFF00", "Yellow"),
        ("#FF00FF", "Magenta"),
        ("#00FFFF", "Cyan"),
        ("#FFFFFF", "White")
    ]
    private let widths: [Double] = [1, 2, 4, 8, 12]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geometry in
                    Canvas { context, size in
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                        SketchRenderer.draw(strokes: model.strokes, eraserColor: .white, in: context)
                        if model.currentPoints.count > 1 {
                            let liveStroke = SketchStroke(points: model.currentPoints, color: model.isErasing ? "eraser" : model.selectedColor, width: model.selectedWidth)
                            SketchRenderer.draw(strokes: [liveStroke], eraserColor: .white, in: context)
                        }
                    }
                    .background(Color.white)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in model.appendPoint(value.location) }
                            .onEnded { _ in model.endStroke() }
                    )
                    .onAppear { canvasSize = geometry.size }
                    .onChange(of: geometry.size) { _, newValue in canvasSize = newValue }
                    .accessibilityLabel("Sketch drawing canvas")
                    .accessibilityValue("\(model.strokes.count) strokes")
                    .accessibilityAddTraits(.allowsDirectInteraction)
                    .accessibilityIdentifier("sketchCanvas")
                }
                if isConfirmingClear {
                    clearConfirmationBanner
                }
                controls
            }
            .onKeyPress(keys: [.escape], phases: .down) { press in
                guard isConfirmingClear, press.modifiers.isEmpty else { return .ignored }
                isConfirmingClear = false
                return .handled
            }
            .onKeyPress(phases: .down) { press in
                guard isConfirmingClear,
                      let trigger = benchInputConfig.resolveKeyPress(
                          keyEquivalent: press.key,
                          characters: press.characters,
                          modifiers: press.modifiers,
                          isTextFieldFocused: false
                      ) else {
                    return .ignored
                }
                if trigger == .confirm {
                    model.clear()
                    isConfirmingClear = false
                    return .handled
                }
                if trigger == .cancel {
                    isConfirmingClear = false
                    return .handled
                }
                return .ignored
            }
            .onAppear {
                gameControllerTrigger.activate { trigger in
                    guard isConfirmingClear else { return }
                    if trigger == .confirm {
                        model.clear()
                        isConfirmingClear = false
                    } else if trigger == .cancel {
                        isConfirmingClear = false
                    }
                }
            }
            .onDisappear {
                gameControllerTrigger.deactivate()
            }
            #if os(iOS)
            .background(
                BenchHardwareKeyInterceptor(
                    shouldHoldFirstResponder: isConfirmingClear,
                    priorityNavigationKeys: [],
                    onRemappableKey: { key, modifiers in
                        guard isConfirmingClear,
                              let trigger = benchInputConfig.resolveRemappableKey(
                                  key,
                                  modifiers: modifiers,
                                  isTextFieldFocused: false
                              ) else {
                            return false
                        }
                        if trigger == .confirm {
                            model.clear()
                            isConfirmingClear = false
                            return true
                        }
                        if trigger == .cancel {
                            isConfirmingClear = false
                            return true
                        }
                        return false
                    },
                    onCharacterKey: { character, characters, modifiers in
                        guard isConfirmingClear,
                              let trigger = benchInputConfig.resolveKeyPress(
                                  keyCharacter: character,
                                  characters: characters,
                                  modifiers: modifiers,
                                  isTextFieldFocused: false
                              ) else {
                            return false
                        }
                        if trigger == .confirm {
                            model.clear()
                            isConfirmingClear = false
                            return true
                        }
                        if trigger == .cancel {
                            isConfirmingClear = false
                            return true
                        }
                        return false
                    },
                    onDirectTrigger: { trigger in
                        guard isConfirmingClear else { return false }
                        if trigger == .confirm {
                            model.clear()
                            isConfirmingClear = false
                            return true
                        }
                        if trigger == .cancel {
                            isConfirmingClear = false
                            return true
                        }
                        return false
                    },
                    onEscape: {
                        guard isConfirmingClear else { return false }
                        isConfirmingClear = false
                        return true
                    }
                )
                .frame(width: 1, height: 1)
            )
            #elseif os(macOS)
            .background(
                BenchHardwareKeyInterceptor(
                    onRemappableKey: { key, modifiers, _ in
                        guard isConfirmingClear,
                              let trigger = benchInputConfig.resolveRemappableKey(
                                  key,
                                  modifiers: modifiers,
                                  isTextFieldFocused: false
                              ) else {
                            return false
                        }
                        if trigger == .confirm {
                            model.clear()
                            isConfirmingClear = false
                            return true
                        }
                        if trigger == .cancel {
                            isConfirmingClear = false
                            return true
                        }
                        return false
                    },
                    onEscape: { _ in
                        guard isConfirmingClear else { return false }
                        isConfirmingClear = false
                        return true
                    }
                )
                .frame(width: 0, height: 0)
            )
            #endif
            .navigationTitle("Sketch")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(model.isEmpty)
                        .accessibilityIdentifier("saveSketchButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 480)
        #endif
    }

    private var clearConfirmationBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Clear all \(model.strokes.count) stroke\(model.strokes.count == 1 ? "" : "s")?")
                .font(.headline)
                .foregroundStyle(.primary)
            HStack(spacing: 12) {
                Button(role: .destructive) {
                    model.clear()
                    isConfirmingClear = false
                } label: {
                    Text("Clear Sketch")
                        .frame(maxWidth: .infinity, minHeight: minTapTarget)
                }
                .buttonStyle(.borderedProminent)
                .tint(ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: true))
                .accessibilityIdentifier("confirmClearSketchButton")

                Button("Cancel", role: .cancel) {
                    isConfirmingClear = false
                }
                .frame(maxWidth: .infinity, minHeight: minTapTarget)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("cancelClearSketchButton")
            }
        }
        .padding(12)
        .background(
            ReadingComfortColors.cardSurface(for: colorScheme, increasedContrast: isHighContrast),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(ReadingComfortColors.cardBorder(for: colorScheme, increasedContrast: true), lineWidth: 1.5)
        )
        .padding(.horizontal)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sketchClearConfirmationBanner")
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(colors, id: \.hex) { swatch in
                            let isSelected = model.selectedColor == swatch.hex && !model.isErasing
                            Button {
                                model.selectColor(swatch.hex)
                            } label: {
                                Circle()
                                    .fill(Color(hex: swatch.hex))
                                    .frame(width: 24, height: 24)
                                    .overlay(Circle().stroke(.secondary, lineWidth: isSelected ? 2.5 : 0.5))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(swatch.name) pen color")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("sketchColor_\(swatch.hex)")
                        }
                    }
                }
                Button {
                    model.toggleEraser()
                } label: {
                    Image(systemName: model.isErasing ? "eraser.fill" : "eraser")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Eraser")
                .accessibilityValue(model.isErasing ? "Selected" : "Not selected")
                .accessibilityAddTraits(model.isErasing ? .isSelected : [])
                .accessibilityIdentifier("sketchEraserButton")
                .help("Eraser")
            }
            HStack {
                Picker("Stroke width", selection: $model.selectedWidth) {
                    ForEach(widths, id: \.self) { width in
                        Text("\(Int(width))pt").tag(width)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Stroke width")
                Button("Clear") {
                    isConfirmingClear = true
                }
                .disabled(model.isEmpty)
                .accessibilityIdentifier("sketchClearButton")
                Button("Undo") {
                    model.undo()
                }
                .disabled(model.isEmpty)
                .accessibilityIdentifier("sketchUndoButton")
            }
        }
        .padding()
    }

    private func save() {
        guard let data = model.encode(size: canvasSize) else { return }
        onSave(data)
    }
}

enum SketchRenderer {
    static func draw(strokes: [SketchStroke], eraserColor: Color, in context: GraphicsContext) {
        for stroke in strokes {
            guard stroke.points.count > 1 else { continue }
            var path = Path()
            path.move(to: CGPoint(x: stroke.points[0].x, y: stroke.points[0].y))
            for point in stroke.points.dropFirst() {
                path.addLine(to: CGPoint(x: point.x, y: point.y))
            }
            let color: Color = stroke.color == "eraser" ? eraserColor : Color(hex: stroke.color)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: stroke.width, lineCap: .round, lineJoin: .round))
        }
    }
}

extension Color {
    init(hex: String) {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexString.removeAll { $0 == "#" }
        var value: UInt64 = 0
        Scanner(string: hexString).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
