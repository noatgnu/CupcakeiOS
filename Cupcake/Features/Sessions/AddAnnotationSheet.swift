import CupcakeModels
import CupcakeTranscription
import SwiftUI

enum AnnotationKind: String, CaseIterable, Identifiable {
    case text, photo, video, sketch, audio, calculator, molarityCalculator, booking

    var id: String { rawValue }

    var label: String {
        switch self {
        case .text: return "Text"
        case .photo: return "Photo"
        case .video: return "Video"
        case .sketch: return "Sketch"
        case .audio: return "Audio"
        case .calculator: return "Calculator"
        case .molarityCalculator: return "Molarity Calculator"
        case .booking: return "Booking"
        }
    }

    var systemImage: String {
        switch self {
        case .text: return "text.alignleft"
        case .photo: return "photo"
        case .video: return "video"
        case .sketch: return "pencil.and.scribble"
        case .audio: return "mic"
        case .calculator: return "plusminus.circle"
        case .molarityCalculator: return "flask"
        case .booking: return "wrench.and.screwdriver"
        }
    }
}

enum AnnotationScope {
    case step(CachedProtocolStep)
    case session
    case job
}

struct AddAnnotationSheet: View {
    let scope: AnnotationScope
    let sessionName: String
    var stepInstruction: String? = nil
    let sessionServerID: Int64?
    let sessionClientID: UUID

    let onSaveText: (String) -> Void
    let onPickPhoto: (Data) -> Void
    let onPickVideo: (Data, String) -> Void
    let onSaveSketch: (Data) -> Void
    let onSaveAudio: (URL, String?, String?, String?) async throws -> Void
    let onSaveVideo: (URL, String?, String?, String?) async throws -> Void
    let onSaveCalculator: (Data) -> Void
    let onSaveMolarityCalculator: (Data) -> Void
    var contextualVocabulary: [String] = []
    var onSaveMediaToQueue: ((RecordingMode, URL, TranscriptionSnapshot, Bool, Double) async throws -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var selectedKind: AnnotationKind?
    @State private var textDraft = ""
    @State private var isShowingVideoRecorder = false
    @State private var isShowingCameraCapture = false

    private var availableKinds: [AnnotationKind] {
        switch scope {
        case .session:
            return [.photo, .video, .sketch, .audio]
        case .job:
            return [.text, .photo, .video, .sketch, .audio]
        case .step(let step):
            var kinds: [AnnotationKind] = [.text, .photo, .video, .sketch, .calculator, .molarityCalculator, .audio]
            if sessionServerID != nil, step.serverID != nil {
                kinds.append(.booking)
            }
            return kinds
        }
    }

    private var destinationTitle: String {
        switch scope {
        case .session:
            return "Session Notes · \(sessionName)"
        case .job:
            return "Job Notes · \(sessionName)"
        case .step(let step):
            if let section = step.section?.sectionDescription, !section.isEmpty {
                return "Step in \(section) · \(sessionName)"
            }
            return "Protocol Step · \(sessionName)"
        }
    }

    private var destinationHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Adding to")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(destinationTitle)
                .font(.subheadline.weight(.semibold))
            if let stepInstruction, !stepInstruction.isEmpty {
                Text(stepInstruction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("annotationDestination")
    }

    var body: some View {
        VStack(spacing: 0) {
            if selectedKind != nil {
                destinationHeader
                    .background(.bar)
            }
            if isShowingVideoRecorder {
                RecordMediaAnnotationSheet(initialMode: .video, onSaveLocally: saveRecordedMedia, onSaved: { dismiss() }, contextualVocabulary: contextualVocabulary, onSaveToQueue: onSaveMediaToQueue)
            } else {
            switch selectedKind {
            case nil:
                kindPicker
            case .text:
                textForm
            case .photo:
                filePickerScreen(title: "Add Photo") {
                    #if os(iOS)
                    if CameraPhotoCaptureAvailability.isAvailable {
                        Button {
                            isShowingCameraCapture = true
                        } label: {
                            Label("Take Photo…", systemImage: "camera.fill")
                        }
                        .accessibilityIdentifier("takePhotoButton")
                    }
                    #endif
                    PhotoAnnotationButton(label: "Choose Photo…") { data in
                        onPickPhoto(data)
                        dismiss()
                    }
                    .accessibilityIdentifier("addPhotoButton")
                }
                #if os(iOS)
                .fullScreenCover(isPresented: $isShowingCameraCapture) {
                    CameraPhotoCaptureView(
                        onCapture: { data in
                            isShowingCameraCapture = false
                            onPickPhoto(data)
                            dismiss()
                        },
                        onCancel: {
                            isShowingCameraCapture = false
                        }
                    )
                    .ignoresSafeArea()
                }
                #endif
            case .video:
                filePickerScreen(title: "Add Video") {
                    Button {
                        isShowingVideoRecorder = true
                    } label: {
                        Label("Record Video…", systemImage: "video.fill")
                    }
                    .accessibilityIdentifier("recordVideoButton")
                    VideoAnnotationButton(label: "Choose Video…") { data, fileExtension in
                        onPickVideo(data, fileExtension)
                        dismiss()
                    }
                    .accessibilityIdentifier("addVideoButton")
                }
            case .sketch:
                SketchCanvasView(onSave: { data in
                    onSaveSketch(data)
                    dismiss()
                }, onCancel: { dismiss() })
            case .audio:
                RecordMediaAnnotationSheet(
                    initialMode: .audio,
                    onSaveLocally: saveRecordedMedia,
                    onSaved: { dismiss() },
                    contextualVocabulary: contextualVocabulary,
                    onSaveToQueue: onSaveMediaToQueue
                )
            case .calculator:
                CalculatorAnnotationView(onSave: { data in
                    onSaveCalculator(data)
                    dismiss()
                }, onCancel: { dismiss() })
            case .molarityCalculator:
                MolarityCalculatorAnnotationView(onSave: { data in
                    onSaveMolarityCalculator(data)
                    dismiss()
                }, onCancel: { dismiss() })
            case .booking:
                if case .step(let step) = scope, let sessionServerID, let stepServerID = step.serverID {
                    BookInstrumentAnnotationSheet(
                        sessionServerID: sessionServerID,
                        sessionClientID: sessionClientID,
                        stepServerID: stepServerID,
                        stepClientID: step.clientID
                    )
                }
            }
            }
        }
    }

    private var kindPicker: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    destinationHeader
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], spacing: 8) {
                        ForEach(availableKinds) { kind in
                            Button {
                                selectedKind = kind
                            } label: {
                                Label(kind.label, systemImage: kind.systemImage)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 8)
                            .accessibilityIdentifier("annotationKind_\(kind.rawValue)")
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom)
                }
            }
            .navigationTitle("Add Annotation")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 300)
        #endif
    }

    private var textForm: some View {
        NavigationStack {
            Form {
                TextField("Note", text: $textDraft, axis: .vertical)
                    .lineLimit(5...10)
                    .accessibilityIdentifier("noteTextField")
            }
            .navigationTitle("Add Note")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSaveText(textDraft)
                        dismiss()
                    }
                    .disabled(textDraft.isEmpty)
                    .accessibilityIdentifier("saveNoteButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 240)
        #endif
    }

    private func saveRecordedMedia(mode: RecordingMode, url: URL, transcription: String?, language: String?, translation: String?) async throws {
        switch mode {
        case .audio: try await onSaveAudio(url, transcription, language, translation)
        case .video: try await onSaveVideo(url, transcription, language, translation)
        }
    }

    @ViewBuilder
    private func filePickerScreen<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            List { content() }
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 200)
        #endif
    }
}
