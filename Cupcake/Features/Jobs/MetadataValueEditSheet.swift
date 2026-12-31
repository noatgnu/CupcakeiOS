import CupcakeModels
import CupcakeNetworking
import CupcakeOntology
import CupcakeSync
import SwiftData
import SwiftUI

enum UnimodMapping {
    private static let knownPositions = ["Anywhere", "Protein N-term", "Protein C-term", "Any N-term", "Any C-term"]
    private static let classificationToModificationType: [String: String] = [
        "Post-translational": "Variable",
        "Chemical derivatization": "Fixed",
        "Artefact": "Variable",
        "Pre-translational": "Fixed",
        "Multiple": "Variable",
        "Other": "Variable",
    ]

    static func position(from unimodPosition: String) -> String {
        knownPositions.contains(unimodPosition) ? unimodPosition : "Anywhere"
    }

    static func modificationType(from classification: String) -> String? {
        classificationToModificationType[classification]
    }
}

extension Notification.Name {
    static let metadataColumnUndoableEdit = Notification.Name("metadataColumnUndoableEdit")
}

struct MetadataUndoableEditPayload {
    let metadataTableServerID: Int64
    let label: String
    let patch: MetadataColumnPatch
}

struct MetadataCellEditTarget: Identifiable {
    let column: CachedMetadataColumn
    let sampleIndex: Int?
    let sampleIndices: [Int]?

    init(column: CachedMetadataColumn, sampleIndex: Int? = nil, sampleIndices: [Int]? = nil) {
        self.column = column
        self.sampleIndex = sampleIndex
        self.sampleIndices = sampleIndices
    }

    var id: String {
        if let sampleIndices, !sampleIndices.isEmpty {
            return "\(column.serverID)_group_\(sampleIndices.map(String.init).joined(separator: ","))"
        }
        return "\(column.serverID)_\(sampleIndex.map(String.init) ?? "default")"
    }
}

struct MetadataValueEditWindowID: Codable, Hashable {
    let namespaceID: UUID
    let columnServerID: Int64
    let sampleIndex: Int?
    let sampleIndices: [Int]?
    let sampleCount: Int
    let jobServerID: Int64?

    init(
        namespaceID: UUID,
        columnServerID: Int64,
        sampleIndex: Int? = nil,
        sampleIndices: [Int]? = nil,
        sampleCount: Int = 0,
        jobServerID: Int64? = nil
    ) {
        self.namespaceID = namespaceID
        self.columnServerID = columnServerID
        self.sampleIndex = sampleIndex
        self.sampleIndices = sampleIndices
        self.sampleCount = sampleCount
        self.jobServerID = jobServerID
    }
}

struct MetadataValueEditWindowContent: View {
    let windowID: MetadataValueEditWindowID?
    let ontologyStore: ModelContainer

    @Query private var columns: [CachedMetadataColumn]

    private var column: CachedMetadataColumn? {
        guard let windowID else { return nil }
        return columns.first { $0.serverID == windowID.columnServerID }
    }

    var body: some View {
        if let windowID, let column {
            MetadataValueEditSheet(
                column: column,
                sampleIndex: windowID.sampleIndex,
                sampleIndices: windowID.sampleIndices,
                sampleCount: windowID.sampleCount,
                jobServerID: windowID.jobServerID,
                ontologyStore: ontologyStore
            )
        } else {
            ContentUnavailableView("Column Not Found", systemImage: "questionmark.square.dashed")
        }
    }
}

struct MetadataValueEditSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.modelContext) private var modelContext
    @Environment(\.namespaceID) private var namespaceID
    @Query private var labGroups: [CachedLabGroup]

    let column: CachedMetadataColumn
    let sampleIndex: Int?
    let sampleIndices: [Int]?
    let sampleCount: Int
    let jobServerID: Int64?
    let ontologyStore: ModelContainer

    @State private var value: String
    @State private var suggestions: [OntologySuggestionDTO] = []
    @State private var matchType: OntologyMatchType = .contains
    @State private var searchTask: Task<Void, Never>?
    @State private var personalFavourites: [CachedFavouriteOptionSnapshot] = []
    @State private var labGroupFavourites: [CachedFavouriteOptionSnapshot] = []
    @State private var globalFavourites: [CachedFavouriteOptionSnapshot] = []
    @State private var selectedFavouriteScope: FavouriteScope = .personal
    @State private var selectedLabGroupID: Int64?
    @State private var favouriteSearchText = ""
    @State private var favouriteDisplayNameOverride = ""
    @State private var projectHistoryValues: [String] = []
    @State private var projectSessionAnnotationValues: [String] = []
    @State private var keyValueFields: [String: String] = [:]
    @State private var ageYears = ""
    @State private var ageMonths = ""
    @State private var ageDays = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var isShowingFavouritesManagementSheet = false
    @State private var offlineOntologyType: String?
    @State private var offlineCustomFilters: [String: [String: String]]?
    @State private var availableSpecifications: [(key: String, spec: [String: String])] = []

    private let specialSyntaxType: SDRFSpecialSyntaxType?

    init(
        column: CachedMetadataColumn,
        sampleIndex: Int? = nil,
        sampleIndices: [Int]? = nil,
        sampleCount: Int = 0,
        jobServerID: Int64?,
        ontologyStore: ModelContainer
    ) {
        self.column = column
        self.sampleIndex = sampleIndex
        self.sampleIndices = sampleIndices
        self.sampleCount = sampleCount
        self.jobServerID = jobServerID
        self.ontologyStore = ontologyStore
        let seedSample = sampleIndex ?? sampleIndices?.first
        let initialValue: String
        if let seedSample {
            let modifierValue = column.modifiers.first { SampleIndexTextParser.parse($0.samples).contains(seedSample) }?.value
            initialValue = modifierValue ?? column.value ?? ""
        } else {
            initialValue = column.value ?? ""
        }
        _value = State(initialValue: initialValue)
        let syntaxType = SDRFSyntaxDetector.detect(columnName: column.name, columnType: column.type)
        specialSyntaxType = syntaxType
        switch syntaxType {
        case .modification:
            _keyValueFields = State(initialValue: SDRFKeyValueSyntax.parse(initialValue, allowedKeys: SDRFModificationKeys.order))
        case .cleavage:
            _keyValueFields = State(initialValue: SDRFKeyValueSyntax.parse(initialValue, allowedKeys: SDRFCleavageKeys.order))
        case .spikedCompound:
            _keyValueFields = State(initialValue: SDRFKeyValueSyntax.parse(initialValue, allowedKeys: SDRFSpikedCompoundKeys.order))
        case .age:
            if let parsed = SDRFAgeSyntax.parse(initialValue) {
                _ageYears = State(initialValue: parsed.years)
                _ageMonths = State(initialValue: parsed.months)
                _ageDays = State(initialValue: parsed.days)
            }
        case nil:
            break
        }
    }

    private var resolvedOntologyType: String? {
        column.ontologyType ?? offlineOntologyType
    }

    private var hasOntologyType: Bool {
        resolvedOntologyType != nil && !column.readonly && (specialSyntaxType == nil || specialSyntaxType == .modification)
    }

    private var effectiveLabGroupID: Int64? {
        selectedLabGroupID ?? labGroups.first?.serverID
    }

    private var effectiveSampleIndices: [Int]? {
        if let sampleIndices, !sampleIndices.isEmpty {
            return Array(Set(sampleIndices)).sorted()
        }
        return sampleIndex.map { [$0] }
    }

    private var columnRules: MetadataEditorColumnRules {
        MetadataEditorColumnRules.from(column: column)
    }

    private var currentValidationWarning: String? {
        MetadataEditorEngine.validateValue(valueToSave, rules: columnRules)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(column.displayName ?? column.name) {
                    if let targetIndices = effectiveSampleIndices {
                        Text("Editing \(MetadataEditorEngine.formatSampleRanges(targetIndices))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    switch specialSyntaxType {
                    case .modification:
                        SDRFKeyValueInputView(fieldSpecs: SDRFModificationFieldSpecs.all, fields: $keyValueFields) { key, newValue in
                            if key == "NT" {
                                scheduleSearch(text: newValue)
                            }
                        }
                    case .cleavage:
                        SDRFKeyValueInputView(fieldSpecs: SDRFCleavageFieldSpecs.all, fields: $keyValueFields)
                    case .spikedCompound:
                        SDRFKeyValueInputView(fieldSpecs: SDRFSpikedCompoundFieldSpecs.all, fields: $keyValueFields)
                    case .age:
                        SDRFAgeInputView(years: $ageYears, months: $ageMonths, days: $ageDays)
                    case nil:
                        TextField("Value", text: $value)
                            .accessibilityIdentifier("metadataValueField")
                            .onChange(of: value) {
                                scheduleSearch(text: value)
                            }
                        if hasOntologyType {
                            Picker("Match", selection: $matchType) {
                                ForEach(OntologyMatchType.allCases) { option in
                                    Text(option.label).tag(option)
                                }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("metadataValueMatchTypePicker")
                            .onChange(of: matchType) {
                                scheduleSearch(text: value)
                            }
                        }
                        HStack {
                            Button("Not Applicable") { value = "not applicable" }
                                .accessibilityIdentifier("metadataValueNotApplicableButton")
                            Spacer()
                            Button("Not Available") { value = "not available" }
                                .accessibilityIdentifier("metadataValueNotAvailableButton")
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                    if let warning = currentValidationWarning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("metadataValueValidationWarning")
                    }
                    let allowedValues = columnRules.effectiveAllowedValues
                    if !allowedValues.isEmpty, !column.readonly {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(allowedValues, id: \.self) { option in
                                    Button(option) { value = option }
                                        .buttonStyle(.bordered)
                                        .font(.caption)
                                }
                            }
                        }
                    }
                }
                if hasOntologyType, !suggestions.isEmpty {
                    Section("Suggestions") {
                        ForEach(suggestions) { suggestion in
                            Button {
                                selectSuggestion(suggestion)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(suggestion.displayName)
                                    if let subtitle = suggestionSubtitle(suggestion) {
                                        Text(subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("ontologySuggestionRow_\(suggestion.displayName)")
                        }
                    }
                }
                if specialSyntaxType == .modification, !availableSpecifications.isEmpty {
                    Section("Specifications") {
                        ForEach(availableSpecifications, id: \.key) { entry in
                            Button {
                                applySpecification(entry.spec)
                            } label: {
                                Text(specificationSummary(entry.spec))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("specificationRow_\(entry.key)")
                        }
                    }
                }
                if !column.readonly {
                    Section("Favourites") {
                        Picker("Category", selection: $selectedFavouriteScope) {
                            ForEach(FavouriteScope.allCases, id: \.self) { scope in
                                Text(scope.label).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityIdentifier("favouriteScopePicker")
                        .onChange(of: selectedFavouriteScope) { favouriteSearchText = "" }
                        if selectedFavouriteScope == .labGroup, labGroups.count > 1 {
                            Picker("Lab Group", selection: $selectedLabGroupID) {
                                ForEach(labGroups, id: \.serverID) { labGroup in
                                    Text(labGroup.name).tag(Int64?.some(labGroup.serverID))
                                }
                            }
                            .accessibilityIdentifier("favouriteLabGroupPicker")
                            .onChange(of: selectedLabGroupID) {
                                Task { await loadLabGroupFavourites() }
                            }
                        }
                        if favourites(for: selectedFavouriteScope).count > 5 {
                            TextField("Filter", text: $favouriteSearchText)
                                .accessibilityIdentifier("favouriteSearchField")
                        }
                        favouritesList(for: selectedFavouriteScope)
                    }
                    Button("Manage My Favourites…") {
                        if PlatformWindowPreference.prefersSeparateWindow {
                            PlatformWindowPreference.openOrFocusWindow(id: "favourites-manager", namespaceID: namespaceID, using: openWindow)
                        } else {
                            isShowingFavouritesManagementSheet = true
                        }
                    }
                    .accessibilityIdentifier("manageFavouritesButton")
                }
                if !column.readonly, !projectSessionAnnotationValues.isEmpty {
                    Section("Project Session Annotations") {
                        ForEach(projectSessionAnnotationValues, id: \.self) { annotationValue in
                            Button {
                                value = annotationValue
                            } label: {
                                Text(annotationValue)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("projectSessionAnnotationValue_\(annotationValue)")
                        }
                    }
                }
                if !column.readonly, !projectHistoryValues.isEmpty {
                    Section("Project History") {
                        ForEach(projectHistoryValues, id: \.self) { historyValue in
                            Button {
                                value = historyValue
                            } label: {
                                Text(historyValue)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(sampleIndex.map { "Edit Value, Sample \($0)" } ?? "Edit Value")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { closeEditor() }
                }
                #if !os(macOS)
                ToolbarItem(placement: .confirmationAction) {
                    saveButton
                }
                #endif
            }
        }
        #if os(macOS)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                saveButton
                    .buttonStyle(.borderedProminent)
            }
            .padding()
            .background(.bar)
        }
        .frame(minWidth: 360, minHeight: 480)
        #endif
        .alert("Couldn't save value", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            loadOfflineOntologyConfig()
            if selectedLabGroupID == nil {
                selectedLabGroupID = labGroups.first?.serverID
            }
            await loadFavourites()
            await loadProjectHistory()
        }
        .sheet(isPresented: $isShowingFavouritesManagementSheet, onDismiss: {
            Task { await loadFavourites() }
        }) {
            NavigationStack {
                FavouritesManagementSheet()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isShowingFavouritesManagementSheet = false }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 380, minHeight: 440)
            #endif
        }
    }

    private func loadOfflineOntologyConfig() {
        guard specialSyntaxType == nil || specialSyntaxType == .modification else { return }
        if column.ontologyType == nil {
            let context = ModelContext(ontologyStore)
            let columnName = column.name
            if let template = try? context.fetch(
                FetchDescriptor<CachedColumnTemplate>(predicate: #Predicate { $0.columnName == columnName })
            ).first, let ontologyType = template.ontologyType {
                offlineOntologyType = ontologyType
                if let filtersJSON = template.customOntologyFilters, let data = filtersJSON.data(using: .utf8) {
                    offlineCustomFilters = try? JSONDecoder().decode([String: [String: String]].self, from: data)
                }
                return
            }
            if let fallback = SDRFColumnOntologyMapping.defaultConfig(for: column.name) {
                offlineOntologyType = fallback.ontologyType
                offlineCustomFilters = fallback.customFilters
            }
        }
    }

    private func favourites(for scope: FavouriteScope) -> [CachedFavouriteOptionSnapshot] {
        switch scope {
        case .personal: personalFavourites
        case .labGroup: labGroupFavourites
        case .global: globalFavourites
        }
    }

    @ViewBuilder
    private func favouritesList(for scope: FavouriteScope) -> some View {
        let allItems = favourites(for: scope)
        let items = favouriteSearchText.isEmpty
            ? allItems
            : allItems.filter { ($0.displayValue ?? $0.value ?? "").localizedCaseInsensitiveContains(favouriteSearchText) }
        if allItems.isEmpty {
            Text("None yet")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if items.isEmpty {
            Text("No matches for \"\(favouriteSearchText)\"")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(items) { favourite in
                Button {
                    value = favourite.displayValue ?? favourite.value ?? ""
                } label: {
                    Text(favourite.displayValue ?? favourite.value ?? "")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        TextField("Display Name (optional)", text: $favouriteDisplayNameOverride)
            .font(.caption)
            .accessibilityIdentifier("favouriteDisplayNameField")
        Button("Add Current Value to \(scope.label)") {
            Task { await addToFavourites(scope: scope) }
        }
        .font(.caption)
        .disabled(scope == .labGroup && effectiveLabGroupID == nil)
        .accessibilityIdentifier("addFavourite_\(scope.label)")
    }

    private enum FavouriteScope: CaseIterable, Hashable {
        case personal
        case labGroup
        case global

        var label: String {
            switch self {
            case .personal: "Personal"
            case .labGroup: "Lab Group"
            case .global: "Global"
            }
        }
    }

    private func loadFavourites() async {
        let services = appSession.makeSyncServices()
        let columnName = column.name
        let userID = appSession.currentUserID

        async let personal: [CachedFavouriteOptionSnapshot] = {
            guard let userID else { return [] }
            return await services.favouriteMetadataOptionSync.fetchPersonalFavouritesCached(columnName: columnName, userID: userID)
        }()
        async let global: [CachedFavouriteOptionSnapshot] = services.favouriteMetadataOptionSync.fetchGlobalFavouritesCached(columnName: columnName)

        personalFavourites = await personal
        globalFavourites = await global
        await loadLabGroupFavourites()
    }

    private func loadLabGroupFavourites() async {
        let services = appSession.makeSyncServices()
        let columnName = column.name
        guard let labGroupID = effectiveLabGroupID else {
            labGroupFavourites = []
            return
        }
        labGroupFavourites = await services.favouriteMetadataOptionSync.fetchLabGroupFavouritesCached(columnName: columnName, labGroupID: labGroupID)
    }

    private func loadProjectHistory() async {
        guard !column.readonly, let jobServerID else { return }
        let services = appSession.makeSyncServices()
        let history = try? await services.instrumentJobSync.fetchProjectColumnHistory(
            jobServerID: jobServerID,
            columnName: column.name
        )
        let annotationValues = history?.sessionAnnotationValues ?? []
        let annotatedValues = Set(annotationValues)
        projectSessionAnnotationValues = annotationValues
        projectHistoryValues = history?.values.filter { !annotatedValues.contains($0) } ?? []
    }

    private func addToFavourites(scope: FavouriteScope) async {
        guard !value.isEmpty else { return }
        let displayName = favouriteDisplayNameOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayValue = displayName.isEmpty ? nil : displayName
        let request: CreateFavouriteMetadataOptionRequest
        var labGroupName: String?
        switch scope {
        case .personal:
            guard let userID = appSession.currentUserID else { return }
            request = CreateFavouriteMetadataOptionRequest(name: column.name, type: column.type, value: value, displayValue: displayValue, user: userID)
        case .labGroup:
            guard let labGroupID = effectiveLabGroupID else { return }
            labGroupName = labGroups.first(where: { $0.serverID == labGroupID })?.name
            request = CreateFavouriteMetadataOptionRequest(name: column.name, type: column.type, value: value, displayValue: displayValue, labGroup: labGroupID)
        case .global:
            request = CreateFavouriteMetadataOptionRequest(name: column.name, type: column.type, value: value, displayValue: displayValue, isGlobal: true)
        }
        do {
            let services = appSession.makeSyncServices()
            let clientID = try await services.favouriteMetadataOptionSync.createLocalFavourite(request, labGroupName: labGroupName)
            if appSession.isForceOffline {
                try await services.outboxSync.enqueueCreateFavouriteMetadataOption(clientID: clientID)
            } else {
                do {
                    try await services.favouriteMetadataOptionSync.syncLocallyCreatedFavourite(clientID: clientID)
                } catch let error as APIError {
                    if case .transport = error {
                        try await services.outboxSync.enqueueCreateFavouriteMetadataOption(clientID: clientID)
                    } else {
                        _ = try? await services.favouriteMetadataOptionSync.markDeletedLocally(clientID: clientID)
                        throw error
                    }
                } catch FavouriteMetadataOptionSyncError.noDeviceToken {
                    try await services.outboxSync.enqueueCreateFavouriteMetadataOption(clientID: clientID)
                }
            }
            favouriteDisplayNameOverride = ""
            await loadFavourites()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func suggestionSubtitle(_ suggestion: OntologySuggestionDTO) -> String? {
        var parts: [String] = []
        if let accession = suggestion.fullData?.accession, !accession.isEmpty {
            parts.append(accession)
        }
        if let description = suggestion.description, !description.isEmpty, description != suggestion.displayName {
            parts.append(description)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func selectSuggestion(_ suggestion: OntologySuggestionDTO) {
        guard specialSyntaxType == .modification else {
            value = SDRFColumnOntologyMapping.formatSuggestionValue(
                displayName: suggestion.displayName,
                name: suggestion.fullData?.name,
                accession: suggestion.fullData?.accession
            )
            suggestions = []
            return
        }
        let fullData = suggestion.fullData
        keyValueFields["NT"] = fullData?.name ?? suggestion.displayName
        if let accession = fullData?.accession, !accession.isEmpty {
            keyValueFields["AC"] = accession
        }
        if let composition = fullData?.deltaComposition, !composition.isEmpty {
            keyValueFields["CF"] = composition
        }
        if let monoMass = fullData?.deltaMonoMass, !monoMass.isEmpty {
            keyValueFields["MM"] = monoMass
        }
        availableSpecifications = (fullData?.specifications ?? [:])
            .filter { $0.value["hidden"] != "1" }
            .sorted { $0.key < $1.key }
            .map { (key: $0.key, spec: $0.value) }
        suggestions = []
    }

    private func specificationSummary(_ spec: [String: String]) -> String {
        var parts: [String] = []
        if let site = spec["site"], !site.isEmpty { parts.append("Site: \(site)") }
        if let position = spec["position"], !position.isEmpty { parts.append("Position: \(position)") }
        if let classification = spec["classification"], !classification.isEmpty { parts.append("Class: \(classification)") }
        return parts.isEmpty ? "Specification" : parts.joined(separator: " | ")
    }

    private func applySpecification(_ spec: [String: String]) {
        if let site = spec["site"], !site.isEmpty {
            keyValueFields["TA"] = site
        }
        if let position = spec["position"], !position.isEmpty {
            keyValueFields["PP"] = UnimodMapping.position(from: position)
        }
        if let classification = spec["classification"], let modificationType = UnimodMapping.modificationType(from: classification) {
            keyValueFields["MT"] = modificationType
        }
    }

    private func scheduleSearch(text: String) {
        searchTask?.cancel()
        guard hasOntologyType else { return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else {
                suggestions = []
                return
            }
            let fallbackConfig = SDRFColumnOntologyMapping.defaultConfig(for: column.name)
            do {
                let services = appSession.makeSyncServices()
                var results: [OntologySuggestionDTO] = []
                if column.ontologyType != nil, column.serverID > 0 {
                    results = try await services.metadataColumnSync.fetchOntologySuggestions(columnServerID: column.serverID, search: trimmed, matchType: matchType)
                    if results.isEmpty, let fallbackConfig {
                        results = try await services.metadataColumnSync.fetchOntologySuggestions(
                            ontologyType: fallbackConfig.ontologyType,
                            customFilters: fallbackConfig.customFilters,
                            search: trimmed,
                            match: matchType.rawValue
                        )
                    }
                } else if let ontologyType = resolvedOntologyType {
                    results = try await services.metadataColumnSync.fetchOntologySuggestions(
                        ontologyType: ontologyType,
                        customFilters: offlineCustomFilters ?? fallbackConfig?.customFilters,
                        search: trimmed,
                        match: matchType.rawValue
                    )
                }
                guard !Task.isCancelled else { return }
                suggestions = results
            } catch {
                guard !Task.isCancelled else { return }
                suggestions = await searchOfflineSuggestions(text: trimmed)
            }
        }
    }

    private func searchOfflineSuggestions(text: String) async -> [OntologySuggestionDTO] {
        guard let typeKey = resolvedOntologyType else { return [] }
        let service = OfflineOntologySearchService(modelContainer: ontologyStore)
        let customFilters = offlineCustomFilters ?? SDRFColumnOntologyMapping.defaultConfig(for: column.name)?.customFilters
        let query = SDRFOntologyMapping.query(typeKey: typeKey, customFilters: customFilters)
        guard let buckets = try? await service.search(text: text, queries: [query], matchType: matchType, limitPerQuery: 10),
              let results = buckets[query] else {
            return []
        }
        return results.map { item in
            switch item {
            case .simpleTerm(let term):
                let isSpecies = term.typeKey == CachedSpecies.typeKey
                return OntologySuggestionDTO(
                    id: term.accession ?? term.id,
                    value: isSpecies ? term.title : (term.accession ?? term.title),
                    displayName: term.title,
                    description: term.definition,
                    ontologyType: term.typeKey,
                    fullData: isSpecies ? nil : UnimodFullData(accession: term.accession, name: term.title, definition: term.definition)
                )
            case .taxonomy(let term):
                return OntologySuggestionDTO(
                    id: term.id,
                    value: term.scientificName,
                    displayName: term.scientificName,
                    description: term.commonName,
                    ontologyType: term.typeKey
                )
            case .chemicalCompound(let term):
                return OntologySuggestionDTO(
                    id: term.accession ?? term.id,
                    value: term.name,
                    displayName: term.name,
                    description: term.definition,
                    ontologyType: term.typeKey,
                    fullData: UnimodFullData(accession: term.accession, name: term.name, definition: term.definition)
                )
            case .subcellularLocation(let term):
                return OntologySuggestionDTO(
                    id: term.accession ?? term.id,
                    value: term.title,
                    displayName: term.title,
                    description: term.definition,
                    ontologyType: term.typeKey,
                    fullData: UnimodFullData(accession: term.accession, name: term.title, definition: term.definition)
                )
            case .unimod(let term):
                return OntologySuggestionDTO(
                    id: term.accession ?? term.id,
                    value: term.name,
                    displayName: term.name,
                    description: term.definition,
                    ontologyType: term.typeKey,
                    fullData: UnimodFullData(
                        accession: term.accession,
                        name: term.name,
                        definition: term.definition,
                        deltaMonoMass: term.deltaMonoMass,
                        deltaComposition: term.deltaComposition,
                        specifications: term.specifications
                    )
                )
            }
        }
    }

    private var saveButton: some View {
        Button("Save") {
            Task { await save() }
        }
        .disabled(isSaving || column.readonly)
        .accessibilityIdentifier("saveMetadataValueButton")
    }

    private var valueToSave: String {
        switch specialSyntaxType {
        case .modification:
            return SDRFKeyValueSyntax.format(keyValueFields, keyOrder: SDRFModificationKeys.order)
        case .cleavage:
            return SDRFKeyValueSyntax.format(keyValueFields, keyOrder: SDRFCleavageKeys.order)
        case .spikedCompound:
            return SDRFKeyValueSyntax.format(keyValueFields, keyOrder: SDRFSpikedCompoundKeys.order)
        case .age:
            return SDRFAgeSyntax.format(years: ageYears, months: ageMonths, days: ageDays)
        case nil:
            return value
        }
    }

    private func closeEditor() {
        #if os(macOS)
        dismissWindow()
        #else
        dismiss()
        #endif
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let services = appSession.makeSyncServices()
        let newValue = valueToSave
        let targetIndices = effectiveSampleIndices
        let resolvedBefore: [Int: String]
        let patchIndices: [Int]
        if let targetIndices, !targetIndices.isEmpty {
            let maxIdx = max(sampleCount, targetIndices.max() ?? 0)
            resolvedBefore = MetadataEditorEngine.resolvedValues(for: column, sampleCount: maxIdx)
            patchIndices = targetIndices
        } else if sampleCount > 0 {
            resolvedBefore = MetadataEditorEngine.resolvedValues(for: column, sampleCount: sampleCount)
            let overridden = Set(column.modifiers.flatMap { SampleIndexTextParser.parse($0.samples) })
            patchIndices = (1...sampleCount).filter { !overridden.contains($0) }
        } else {
            resolvedBefore = [:]
            patchIndices = []
        }

        func emitUndoableEdit() {
            guard !patchIndices.isEmpty else { return }
            var beforeChanges: [MetadataSampleCellChange] = []
            var afterChanges: [MetadataSampleCellChange] = []
            for idx in patchIndices {
                let oldVal = resolvedBefore[idx] ?? ""
                if oldVal != newValue {
                    beforeChanges.append(MetadataSampleCellChange(sampleIndex: idx, value: oldVal))
                    afterChanges.append(MetadataSampleCellChange(sampleIndex: idx, value: newValue))
                }
            }
            guard !afterChanges.isEmpty else { return }
            let patch = MetadataColumnPatch(columnKey: String(column.serverID), before: beforeChanges, after: afterChanges)
            let payload = MetadataUndoableEditPayload(
                metadataTableServerID: column.metadataTableServerID,
                label: "Edit \(column.displayName ?? column.name)",
                patch: patch
            )
            NotificationCenter.default.post(name: .metadataColumnUndoableEdit, object: payload)
        }

        if let targetIndices, targetIndices.count > 1 {
            let bulkUpdates = targetIndices.map { BulkSampleValueUpdate(sampleIndex: $0, value: newValue) }
            let bulkRequestEntries = targetIndices.map { BulkUpdateSampleValueEntry(sampleIndex: $0, value: newValue) }
            if column.serverID < 0 || appSession.isForceOffline {
                applyLocalColumnBulkEdit(newValue: newValue, sampleIndices: targetIndices)
                try? await services.metadataColumnSync.applyLocalBulkSampleValueUpdates(
                    columnServerID: column.serverID,
                    updates: bulkUpdates
                )
                try? await services.outboxSync.enqueueBulkUpdateMetadataColumnValues(
                    columnServerID: column.serverID,
                    tableServerID: column.metadataTableServerID,
                    updates: bulkUpdates,
                    expectedUpdatedAt: column.updatedAt
                )
                emitUndoableEdit()
                closeEditor()
                return
            }
            do {
                let response = try await services.metadataColumnSync.bulkUpdateSampleValues(
                    columnServerID: column.serverID,
                    updates: bulkRequestEntries,
                    expectedUpdatedAt: column.updatedAt
                )
                let dto = response.column
                column.value = dto.value
                column.notApplicable = dto.notApplicable
                column.notAvailable = dto.notAvailable
                column.modifiers = dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
                column.updatedAt = dto.updatedAt
                try? modelContext.save()
                emitUndoableEdit()
                closeEditor()
            } catch let error as APIError {
                if case .transport = error {
                    applyLocalColumnBulkEdit(newValue: newValue, sampleIndices: targetIndices)
                    try? await services.metadataColumnSync.applyLocalBulkSampleValueUpdates(
                        columnServerID: column.serverID,
                        updates: bulkUpdates
                    )
                    try? await services.outboxSync.enqueueBulkUpdateMetadataColumnValues(
                        columnServerID: column.serverID,
                        tableServerID: column.metadataTableServerID,
                        updates: bulkUpdates,
                        expectedUpdatedAt: column.updatedAt
                    )
                    emitUndoableEdit()
                    closeEditor()
                } else if case let .http(status, _) = error, status == 409 {
                    if let latest = try? await services.metadataColumnSync.refreshColumnFromServer(columnServerID: column.serverID) {
                        column.value = latest.value
                        column.notApplicable = latest.notApplicable
                        column.notAvailable = latest.notAvailable
                        column.modifiers = latest.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
                        column.updatedAt = latest.updatedAt
                        try? modelContext.save()
                    }
                    errorMessage = "This column was changed on the server since it was loaded. The latest values are now shown. Check them, then save your change again."
                    isShowingError = true
                } else {
                    errorMessage = error.userFacingMessage
                    isShowingError = true
                }
            } catch MetadataColumnSyncError.noDeviceToken {
                applyLocalColumnBulkEdit(newValue: newValue, sampleIndices: targetIndices)
                try? await services.metadataColumnSync.applyLocalBulkSampleValueUpdates(
                    columnServerID: column.serverID,
                    updates: bulkUpdates
                )
                try? await services.outboxSync.enqueueBulkUpdateMetadataColumnValues(
                    columnServerID: column.serverID,
                    tableServerID: column.metadataTableServerID,
                    updates: bulkUpdates,
                    expectedUpdatedAt: column.updatedAt
                )
                emitUndoableEdit()
                closeEditor()
            } catch {
                errorMessage = error.userFacingMessage
                isShowingError = true
            }
            return
        }

        let singleSample = targetIndices?.first
        let sampleIndicesArg = singleSample.map { [$0] }
        let valueType: ColumnValueUpdateType = singleSample != nil ? .sampleSpecific : .default

        if column.serverID < 0 || appSession.isForceOffline {
            applyLocalColumnEdit(newValue: newValue, sampleIndex: singleSample)
            try? await services.metadataColumnSync.applyLocalValueUpdate(
                columnServerID: column.serverID,
                value: newValue,
                sampleIndices: sampleIndicesArg,
                valueType: valueType
            )
            try? await services.outboxSync.enqueueUpdateMetadataColumnValue(
                columnServerID: column.serverID,
                tableServerID: column.metadataTableServerID,
                value: newValue,
                sampleIndices: sampleIndicesArg,
                valueType: valueType,
                expectedUpdatedAt: column.updatedAt
            )
            emitUndoableEdit()
            closeEditor()
            return
        }

        do {
            let dto: MetadataColumnDTO
            if let singleSample {
                dto = try await services.metadataColumnSync.updateColumnValue(
                    columnServerID: column.serverID,
                    value: newValue,
                    sampleIndices: [singleSample],
                    valueType: .sampleSpecific,
                    expectedUpdatedAt: column.updatedAt
                )
            } else {
                dto = try await services.metadataColumnSync.updateColumnValue(
                    columnServerID: column.serverID,
                    value: newValue,
                    expectedUpdatedAt: column.updatedAt
                )
            }
            column.value = dto.value
            column.notApplicable = dto.notApplicable
            column.notAvailable = dto.notAvailable
            column.modifiers = dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
            column.updatedAt = dto.updatedAt
            try? modelContext.save()
            emitUndoableEdit()
            closeEditor()
        } catch let error as APIError {
            if case .transport = error {
                applyLocalColumnEdit(newValue: newValue, sampleIndex: singleSample)
                try? await services.metadataColumnSync.applyLocalValueUpdate(
                    columnServerID: column.serverID,
                    value: newValue,
                    sampleIndices: sampleIndicesArg,
                    valueType: valueType
                )
                try? await services.outboxSync.enqueueUpdateMetadataColumnValue(
                    columnServerID: column.serverID,
                    tableServerID: column.metadataTableServerID,
                    value: newValue,
                    sampleIndices: sampleIndicesArg,
                    valueType: valueType,
                    expectedUpdatedAt: column.updatedAt
                )
                emitUndoableEdit()
                closeEditor()
            } else if case let .http(status, _) = error, status == 409 {
                if let latest = try? await services.metadataColumnSync.refreshColumnFromServer(columnServerID: column.serverID) {
                    column.value = latest.value
                    column.notApplicable = latest.notApplicable
                    column.notAvailable = latest.notAvailable
                    column.modifiers = latest.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
                    column.updatedAt = latest.updatedAt
                    try? modelContext.save()
                }
                errorMessage = "This column was changed on the server since it was loaded. The latest values are now shown. Check them, then save your change again."
                isShowingError = true
            } else {
                errorMessage = error.userFacingMessage
                isShowingError = true
            }
        } catch MetadataColumnSyncError.noDeviceToken {
            applyLocalColumnEdit(newValue: newValue, sampleIndex: singleSample)
            try? await services.metadataColumnSync.applyLocalValueUpdate(
                columnServerID: column.serverID,
                value: newValue,
                sampleIndices: sampleIndicesArg,
                valueType: valueType
            )
            try? await services.outboxSync.enqueueUpdateMetadataColumnValue(
                columnServerID: column.serverID,
                tableServerID: column.metadataTableServerID,
                value: newValue,
                sampleIndices: sampleIndicesArg,
                valueType: valueType,
                expectedUpdatedAt: column.updatedAt
            )
            emitUndoableEdit()
            closeEditor()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func applyLocalColumnBulkEdit(newValue: String, sampleIndices: [Int]) {
        let targetSet = Set(sampleIndices)
        var byValue: [String: [Int]] = [:]
        var orderedValues: [String] = []
        for modifier in column.modifiers {
            let remaining = SampleIndexTextParser.parse(modifier.samples).filter { !targetSet.contains($0) }
            if !remaining.isEmpty {
                if byValue[modifier.value] == nil {
                    orderedValues.append(modifier.value)
                    byValue[modifier.value] = []
                }
                byValue[modifier.value]?.append(contentsOf: remaining)
            }
        }
        if byValue[newValue] == nil {
            orderedValues.append(newValue)
            byValue[newValue] = []
        }
        byValue[newValue]?.append(contentsOf: sampleIndices)
        column.modifiers = orderedValues.compactMap { val in
            guard let indices = byValue[val], !indices.isEmpty else { return nil }
            let compact = compactSampleRanges(indices)
            return MetadataColumnModifier(samples: compact, value: val)
        }
        try? modelContext.save()
    }

    private func compactSampleRanges(_ indices: [Int]) -> String {
        let sorted = Array(Set(indices)).sorted()
        guard !sorted.isEmpty else { return "" }
        var segments: [String] = []
        var start = sorted[0]
        var prev = sorted[0]
        for current in sorted.dropFirst() {
            if current == prev + 1 {
                prev = current
            } else {
                segments.append(start == prev ? "\(start)" : "\(start)-\(prev)")
                start = current
                prev = current
            }
        }
        segments.append(start == prev ? "\(start)" : "\(start)-\(prev)")
        return segments.joined(separator: ",")
    }

    private func applyLocalColumnEdit(newValue: String, sampleIndex: Int?) {
        if let sampleIndex {
            var updatedModifiers: [MetadataColumnModifier] = []
            for modifier in column.modifiers {
                let remaining = SampleIndexTextParser.parse(modifier.samples).filter { $0 != sampleIndex }
                if !remaining.isEmpty {
                    updatedModifiers.append(MetadataColumnModifier(
                        samples: remaining.map(String.init).joined(separator: ","),
                        value: modifier.value
                    ))
                }
            }
            updatedModifiers.append(MetadataColumnModifier(samples: String(sampleIndex), value: newValue))
            column.modifiers = updatedModifiers
        } else {
            column.value = newValue
            let lower = newValue.lowercased()
            column.notApplicable = lower == "not applicable"
            column.notAvailable = lower == "not available"
        }
        try? modelContext.save()
    }
}
