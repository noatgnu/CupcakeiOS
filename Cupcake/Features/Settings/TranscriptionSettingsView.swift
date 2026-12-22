import CupcakeTranscription
import SwiftUI

struct TranscriptionSettingsView: View {
    @Environment(AppSession.self) private var appSession
    @AppStorage("cupcake.transcriptionEngineKind") private var engineKindRawValue: String = TranscriptionEngineKind.apple.rawValue

    @State private var availableModelVariants: [String] = []
    @State private var isLoadingModels = false
    @State private var downloadingVariant: String?
    @State private var downloadProgress: Double = 0
    @State private var downloadedVariants: Set<String> = WhisperModelStore.knownDownloadedVariants
    @State private var activeVariant: String = WhisperModelStore.activeModelVariant
    @State private var errorMessage: String?
    @State private var isShowingError = false

    @State private var vocabularyTerms: [TranscriptionVocabularyTerm] = TranscriptionVocabularyStore.allTerms()
    @State private var newTermText = ""

    @AppStorage(BenchWakeWordModelStore.enabledDefaultsKey) private var wakeWordEnabled = false
    @AppStorage(BenchWakeWordModelStore.phraseDefaultsKey) private var wakeWordPhrase = BenchWakeWordModelStore.defaultPhrase
    @AppStorage(BenchWakeWordModelStore.sensitivityDefaultsKey) private var wakeWordSensitivityRaw = BenchWakeWordSensitivity.normalLab.rawValue
    @AppStorage(BenchSLMEngine.enabledDefaultsKey) private var benchSLMEnabled = false
    @State private var isWakeWordModelDownloaded = BenchWakeWordModelStore.isDownloaded()
    @State private var isDownloadingWakeWordModel = false
    @State private var wakeWordDownloadProgress: Double = 0
    @State private var isShowingBenchQRDeck = false

    private var engineKind: Binding<TranscriptionEngineKind> {
        Binding(
            get: { TranscriptionEngineKind(rawValue: engineKindRawValue) ?? .apple },
            set: { engineKindRawValue = $0.rawValue }
        )
    }

    private var isOverridingForInstance: Bool {
        appSession.transcriptionEngineOverride != nil
    }

    private var instanceEngineOverride: Binding<TranscriptionEngineKind> {
        Binding(
            get: { appSession.transcriptionEngineOverride ?? TranscriptionEngineKind(rawValue: engineKindRawValue) ?? .apple },
            set: { appSession.setTranscriptionEngineOverride($0) }
        )
    }

    var body: some View {
        Form {
            Section("Engine") {
                Picker("Engine", selection: engineKind) {
                    ForEach(TranscriptionEngineKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("transcriptionEnginePicker")
            }

            if appSession.activeInstance != nil {
                Section {
                    Toggle(
                        "Override for This Instance",
                        isOn: Binding(
                            get: { isOverridingForInstance },
                            set: { isOn in appSession.setTranscriptionEngineOverride(isOn ? (appSession.transcriptionEngineOverride ?? TranscriptionEngineKind(rawValue: engineKindRawValue) ?? .apple) : nil) }
                        )
                    )
                    .accessibilityIdentifier("transcriptionEngineOverrideToggle")
                    if isOverridingForInstance {
                        Picker("Engine Override", selection: instanceEngineOverride) {
                            ForEach(TranscriptionEngineKind.allCases) { kind in
                                Text(kind.label).tag(kind)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityIdentifier("transcriptionEngineOverridePicker")
                    }
                } header: {
                    Text("This Instance")
                } footer: {
                    Text("Downloaded models and custom vocabulary are shared across all instances; only which engine is active can differ per instance.")
                }
            }

            if engineKind.wrappedValue == .whisperKit {
                Section("WhisperKit Models") {
                    if isLoadingModels {
                        ProgressView("Loading available models…")
                    } else if availableModelVariants.isEmpty {
                        Text("No models found.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(availableModelVariants, id: \.self) { variant in
                            modelRow(for: variant)
                        }
                    }
                }
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Offline Wake-Word Model")
                        Text(isWakeWordModelDownloaded ? "sherpa-onnx GigaSpeech KWS (~5 MB, Ready)" : "sherpa-onnx GigaSpeech KWS (~15 MB download)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isDownloadingWakeWordModel {
                        ProgressView(value: wakeWordDownloadProgress)
                            .frame(width: 80)
                    } else if isWakeWordModelDownloaded {
                        Button("Delete", role: .destructive) {
                            deleteWakeWordModel()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("deleteWakeWordModelButton")
                    } else {
                        Button("Download") {
                            Task { await downloadWakeWordModel() }
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("downloadWakeWordModelButton")
                    }
                }
                Toggle("Enable Wake Word in Bench Mode", isOn: $wakeWordEnabled)
                    .disabled(!isWakeWordModelDownloaded)
                    .accessibilityIdentifier("enableWakeWordToggle")
                TextField("Wake Phrase (e.g. Hey Cupcake)", text: $wakeWordPhrase)
                    .accessibilityIdentifier("wakeWordPhraseField")
                Picker("Sensitivity", selection: $wakeWordSensitivityRaw) {
                    ForEach(BenchWakeWordSensitivity.allCases) { preset in
                        Text(preset.label).tag(preset.rawValue)
                    }
                }
                .accessibilityIdentifier("wakeWordSensitivityPicker")
            } header: {
                Text("Bench Mode Wake Word")
            } footer: {
                Text("Runs completely on-device while Bench Mode is open. Uses sherpa-onnx keyword spotting with no external network calls.")
            }

            Section {
                let slmStatus = BenchSLMEngine.availabilityStatus()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("On-Device SLM Engine")
                            Text("Experimental")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                        Text(slmStatus.displaySummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("benchSLMStatusText")
                    }
                    Spacer()
                    Image(systemName: slmStatus == .appleFoundationModelsAvailable ? "sparkles" : "cpu")
                        .foregroundStyle(slmStatus == .appleFoundationModelsAvailable ? Color.accentColor : Color.secondary)
                }
                Toggle("Enable Free-Form Multi-Entity Narration", isOn: $benchSLMEnabled)
                    .accessibilityIdentifier("enableBenchSLMToggle")
            } header: {
                Text("Bench Mode On-Device SLM (Experimental)")
            } footer: {
                Text("Experimental: parses complex multi-clause bench dictation into reagent deductions, protocol variations, observations, timers, and metadata updates on-device. Applies to the active step only without automatic unit conversion; always verify every proposed item before tapping Confirm.")
            }

            Section {
                Button {
                    isShowingBenchQRDeck = true
                } label: {
                    Label("Print / Export Bench Action QR Deck (PDF)", systemImage: "qrcode")
                }
                .accessibilityIdentifier("exportBenchQRDeckSettingsButton")
            } header: {
                Text("Bench Action QR Cards")
            } footer: {
                Text("Generate a printable PDF sheet of 8 QR command cards for zero-battery, noise-immune control in Bench Mode Scan Stand.")
            }

            Section("Custom Vocabulary") {
                HStack {
                    TextField("Add a term (e.g. cryo-EM, Rab10 GTPase)", text: $newTermText)
                        .accessibilityIdentifier("newVocabularyTermField")
                    Button("Add") {
                        addTerm()
                    }
                    .disabled(newTermText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("addVocabularyTermButton")
                }
                ForEach(vocabularyTerms) { term in
                    HStack {
                        Text(term.text)
                        Spacer()
                        Button {
                            removeTerm(term)
                        } label: {
                            Image(systemName: "minus.circle")
                                .accessibleTapTarget()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(term.text)")
                        .accessibilityIdentifier("removeVocabularyTermButton_\(term.text)")
                        .help("Remove Term")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Transcription")
        .task { await loadModelsIfNeeded() }
        .alert("Couldn't complete", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sheet(isPresented: $isShowingBenchQRDeck) {
            QRLabelExportSheet.benchActionDeck()
        }
    }

    private func modelRow(for variant: String) -> some View {
        let isDownloaded = downloadedVariants.contains(variant)
        let isActive = activeVariant == variant
        let isDownloading = downloadingVariant == variant

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(variant)
                if isActive {
                    Text("Active")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isDownloading {
                    ProgressView(value: downloadProgress)
                        .frame(width: 80)
                } else if isDownloaded {
                    Button("Delete") {
                        deleteModel(variant)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("deleteWhisperModelButton_\(variant)")
                    if !isActive {
                        Button("Select") {
                            activeVariant = variant
                            WhisperModelStore.activeModelVariant = variant
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("selectWhisperModelButton_\(variant)")
                    }
                } else {
                    Button("Download") {
                        Task { await downloadModel(variant) }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("downloadWhisperModelButton_\(variant)")
                }
            }
        }
    }

    private func loadModelsIfNeeded() async {
        guard availableModelVariants.isEmpty else { return }
        isLoadingModels = true
        defer { isLoadingModels = false }
        do {
            availableModelVariants = try await WhisperModelStore.fetchAvailableModelVariants()
        } catch {
            errorMessage = "Couldn't load the list of WhisperKit models: \(error.localizedDescription)"
            isShowingError = true
        }
    }

    private func downloadModel(_ variant: String) async {
        downloadingVariant = variant
        downloadProgress = 0
        defer { downloadingVariant = nil }
        do {
            try await WhisperModelStore.download(variant: variant) { progress in
                Task { @MainActor in
                    downloadProgress = progress
                }
            }
            downloadedVariants = WhisperModelStore.knownDownloadedVariants
        } catch {
            errorMessage = "Couldn't download \"\(variant)\": \(error.localizedDescription)"
            isShowingError = true
        }
    }

    private func deleteModel(_ variant: String) {
        WhisperModelStore.markDeleted(variant)
        downloadedVariants = WhisperModelStore.knownDownloadedVariants
    }

    private func addTerm() {
        TranscriptionVocabularyStore.add(newTermText)
        vocabularyTerms = TranscriptionVocabularyStore.allTerms()
        newTermText = ""
    }

    private func removeTerm(_ term: TranscriptionVocabularyTerm) {
        TranscriptionVocabularyStore.remove(id: term.id)
        vocabularyTerms = TranscriptionVocabularyStore.allTerms()
    }

    private func downloadWakeWordModel() async {
        isDownloadingWakeWordModel = true
        wakeWordDownloadProgress = 0
        defer { isDownloadingWakeWordModel = false }
        do {
            try await BenchWakeWordModelStore.download { progress in
                Task { @MainActor in
                    wakeWordDownloadProgress = progress
                }
            }
            isWakeWordModelDownloaded = BenchWakeWordModelStore.isDownloaded()
        } catch {
            errorMessage = "Couldn't download wake-word model: \(error.localizedDescription)"
            isShowingError = true
        }
    }

    private func deleteWakeWordModel() {
        do {
            try BenchWakeWordModelStore.deleteModel()
            isWakeWordModelDownloaded = false
            wakeWordEnabled = false
        } catch {
            errorMessage = "Couldn't delete wake-word model: \(error.localizedDescription)"
            isShowingError = true
        }
    }
}
