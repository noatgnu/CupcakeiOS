import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct StorageListView<SectionPicker: View>: View {
    let ontologyStore: ModelContainer
    @ViewBuilder let sectionPicker: () -> SectionPicker

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query private var allStorageObjects: [CachedStorageObject]
    @Query private var allStoredReagents: [CachedStoredReagent]

    @State private var pathStack: [BreadcrumbSegment] = [BreadcrumbSegment(id: nil, name: "Storage")]
    @State private var isShowingAddReagentSheet = false
    @State private var addReagentInitialBarcode: String?
    @State private var isShowingNewLocationSheet = false
    @State private var editLocationTarget: CachedStorageObject?
    @State private var accessLocationTarget: CachedStorageObject?
    @State private var qrLabelLocationTarget: CachedStorageObject?
    @State private var nfcLocationTarget: CachedStorageObject?
    @State private var nfcService = CupcakeNFCService()
    @State private var isShowingBarcodeScanner = false
    @State private var isShowingSimulatedScanner = false
    @State private var simulatedScanBarcode: String?
    @State private var isShowingScanStand = false
    @State private var scanStandStatusText: String?
    @State private var scanStandUnmatchedBarcode: String?
    @State private var bindBarcodeTarget: String?
    @State private var deepLinkedReagentClientID: UUID?
    @State private var unmatchedScannedBarcode: String?
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var copiedLinkMessage: String?
    @State private var locationSearchText = ""
    @State private var reagentSearchText = ""
    @State private var includeSubStorage = false

    private var currentLocationID: Int64? {
        pathStack.last?.id
    }

    private var currentLocationObject: CachedStorageObject? {
        guard let currentLocationID else { return nil }
        return allStorageObjects.first(where: { $0.serverID == currentLocationID })
    }

    private var childObjects: [CachedStorageObject] {
        allStorageObjects
            .filter { $0.storedAtServerID == currentLocationID }
            .filter { locationSearchText.isEmpty || $0.objectName.localizedCaseInsensitiveContains(locationSearchText) }
            .sorted { $0.objectName < $1.objectName }
    }

    private var activeLocationScopeIDs: Set<Int64> {
        guard let currentLocationID else {
            return Set(allStorageObjects.map(\.serverID))
        }
        guard includeSubStorage else { return [currentLocationID] }
        var visited: Set<Int64> = [currentLocationID]
        var queue: [Int64] = [currentLocationID]
        while let parent = queue.first {
            queue.removeFirst()
            for child in allStorageObjects where child.storedAtServerID == parent {
                if visited.insert(child.serverID).inserted {
                    queue.append(child.serverID)
                }
            }
        }
        return visited
    }

    private var reagentsHere: [CachedStoredReagent] {
        if currentLocationID == nil && reagentSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return []
        }
        let scopeIDs = activeLocationScopeIDs
        let query = reagentSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return allStoredReagents
            .filter { !$0.isMissing }
            .filter { reagent in
                guard let locID = reagent.storageObjectServerID else { return currentLocationID == nil }
                return scopeIDs.contains(locID)
            }
            .filter { reagent in
                guard !query.isEmpty else { return true }
                return (reagent.reagentName?.localizedCaseInsensitiveContains(query) == true)
                    || (reagent.barcode?.localizedCaseInsensitiveContains(query) == true)
                    || (reagent.notes?.localizedCaseInsensitiveContains(query) == true)
                    || (reagent.reagentUnit?.localizedCaseInsensitiveContains(query) == true)
            }
            .sorted { ($0.reagentName ?? "") < ($1.reagentName ?? "") }
    }

    private func breadcrumbPath(for storageServerID: Int64?) -> String? {
        guard let storageServerID else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: allStorageObjects.map { ($0.serverID, $0) })
        guard var cursor = byID[storageServerID] else { return nil }
        var parts = [cursor.objectName]
        var visited: Set<Int64> = [cursor.serverID]
        while let parentID = cursor.storedAtServerID, !visited.contains(parentID), let parent = byID[parentID] {
            visited.insert(parentID)
            parts.append(parent.objectName)
            cursor = parent
        }
        return parts.reversed().joined(separator: " > ")
    }

    private func reagentSubtitle(_ reagent: CachedStoredReagent) -> String {
        let unit = reagent.reagentUnit ?? ""
        var text = "\(reagent.quantity.formatted()) \(unit)"
        if reagent.currentQuantity != reagent.quantity {
            text += " (Current: \(reagent.currentQuantity.formatted()) \(unit))"
        }
        return text
    }

    @ViewBuilder
    private func storageLocationRow(_ object: CachedStorageObject) -> some View {
        Button {
            enterLocation(object)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(object.objectName, systemImage: "shippingbox")
                Text(object.objectType)
                    .font(.caption)
                    .foregroundStyle(.primary.opacity(0.72))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("storageLocationRow_\(object.objectName)")
        .tutorialAnchor("storage.location.\(object.serverID)", setAccessibilityIdentifier: false)
        .contextMenu {
            Button {
                editLocationTarget = object
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Button {
                accessLocationTarget = object
            } label: {
                Label("Manage Access", systemImage: "lock.shield")
            }
            if let url = CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: appSession.baseURL?.absoluteString,
                storageObjectServerID: object.serverID
            ) {
                Button {
                    copyLink(url)
                } label: {
                    Label("Copy Share Link", systemImage: "link")
                }
            }
            Button {
                qrLabelLocationTarget = object
            } label: {
                Label("Print / Export QR Label", systemImage: "qrcode")
            }
            if CupcakeNFCAvailability.isSupported {
                Button {
                    nfcLocationTarget = object
                } label: {
                    Label("Write NFC Tag", systemImage: "wave.3.right")
                }
            }
            Button(role: .destructive) {
                Task { await deleteLocation(object) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .accessibilityActions {
            Button("Edit") {
                editLocationTarget = object
            }
            Button("Manage Access") {
                accessLocationTarget = object
            }
            if let url = CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: appSession.baseURL?.absoluteString,
                storageObjectServerID: object.serverID
            ) {
                Button("Copy Share Link") {
                    copyLink(url)
                }
            }
            Button("Print / Export QR Label") {
                qrLabelLocationTarget = object
            }
            if CupcakeNFCAvailability.isSupported {
                Button("Write NFC Tag") {
                    nfcLocationTarget = object
                }
            }
            Button("Delete", role: .destructive) {
                Task { await deleteLocation(object) }
            }
        }
    }

    @ViewBuilder
    private func storedReagentRow(_ reagent: CachedStoredReagent) -> some View {
        NavigationLink(value: reagent.clientID) {
            VStack(alignment: .leading, spacing: 2) {
                Text(reagent.reagentName ?? "Unnamed Reagent")
                if (includeSubStorage || currentLocationID == nil),
                   reagent.storageObjectServerID != currentLocationID,
                   let path = breadcrumbPath(for: reagent.storageObjectServerID) {
                    Text(path)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(reagentSubtitle(reagent))
                    .font(.caption)
                    .foregroundStyle(reagent.currentQuantity != reagent.quantity ? .orange : .secondary)
                if let barcode = reagent.barcode, !barcode.isEmpty {
                    Label(barcode, systemImage: "barcode")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("storedReagentRow_\(reagent.reagentName ?? "")")
        .tutorialAnchor("storage.reagent.\(reagent.clientID.uuidString.lowercased())", setAccessibilityIdentifier: false)
        .accessibilityActions {
            if let serverID = reagent.serverID,
               let url = CupcakeScanPayloadParser.shareURL(
                   serverBaseURLString: appSession.baseURL?.absoluteString,
                   storedReagentServerID: serverID,
                   storageObjectServerID: reagent.storageObjectServerID
               ) {
                Button("Copy Share Link") {
                    copyLink(url)
                }
            }
        }
    }

    var body: some View {
        TwoPanelExplorerView(pathStack: $pathStack) {
            ExplorerList(
                isEmpty: childObjects.isEmpty,
                emptyTitle: "No Sublocations",
                emptySystemImage: "shippingbox",
                emptyMessage: "This location has no sublocations.",
                accessibilityLabel: "Storage locations"
            ) {
                ForEach(childObjects) { object in
                    storageLocationRow(object)
                }
            }
        } detail: {
            VStack(spacing: 0) {
                if let copiedLinkMessage {
                    Label(copiedLinkMessage, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        #if os(iOS)
                        let searchHint = currentLocationID == nil ? "Search all reagents or barcodes" : "Search reagents or barcodes"
                        TextField("Search", text: $reagentSearchText)
                            .accessibleInlineFieldStyle()
                            .accessibilityLabel("Search reagents or barcodes")
                            .accessibilityHint(searchHint)
                            .accessibilityIdentifier("reagentSearchField")
                        #else
                        TextField(
                            currentLocationID == nil ? "Search all reagents or barcodes" : "Search reagents or barcodes",
                            text: $reagentSearchText
                        )
                        .accessibleInlineFieldStyle()
                        .accessibilityLabel("Search reagents or barcodes")
                        .accessibilityIdentifier("reagentSearchField")
                        #endif

                        if currentLocationID != nil {
                            Toggle("Nested", isOn: $includeSubStorage)
                                .toggleStyle(.button)
                                .accessibleTapTarget()
                                .accessibilityIdentifier("storageNestedToggle")
                        }
                    }
                    #if os(iOS)
                    Text(currentLocationID == nil ? "Search all reagents or barcodes" : "Search reagents or barcodes")
                        .font(.caption)
                        .foregroundStyle(Color(uiColor: .label))
                        .fixedSize(horizontal: false, vertical: true)
                    #endif
                }
                .padding(.horizontal)
                .padding(.top, 8)

                ExplorerList(
                    isEmpty: reagentsHere.isEmpty,
                    emptyTitle: "No Reagents",
                    emptySystemImage: "flask",
                    emptyMessage: currentLocationID == nil
                        ? "Select a storage location, search by name/barcode, or scan a barcode."
                        : "This location has no matching reagents.",
                        accessibilityLabel: "Reagents"
                ) {
                    ForEach(reagentsHere) { reagent in
                        storedReagentRow(reagent)
                    }
                }
            }
            .toolbar {
                ToolbarItem {
                    Menu {
                        if BarcodeScannerAvailability.isSupported || appSession.isTutorialNotebook {
                            Button {
                                if appSession.isTutorialNotebook {
                                    isShowingSimulatedScanner = true
                                } else {
                                    isShowingBarcodeScanner = true
                                }
                            } label: {
                                Label("Scan Single Barcode", systemImage: "barcode.viewfinder")
                            }
                            .accessibilityIdentifier("scanStorageBarcodeMenuItem")
                        }
                        Button {
                            scanStandStatusText = nil
                            scanStandUnmatchedBarcode = nil
                            isShowingScanStand = true
                        } label: {
                            Label("Continuous Scan Stand", systemImage: "qrcode.viewfinder")
                        }
                        .accessibilityIdentifier("openStorageScanStandButton")
                        if CupcakeNFCAvailability.isSupported {
                            Button {
                                nfcService.startReading { payload in
                                    Task { await handleScannedPayload(payload) }
                                }
                            } label: {
                                Label("Scan NFC Tag", systemImage: "wave.3.right")
                            }
                            .accessibilityIdentifier("scanStorageNFCButton")
                        }
                    } label: {
                        Label("Scan Barcode", systemImage: "barcode.viewfinder")
                    }
                    .accessibilityIdentifier("scanStorageBarcodeButton")
                    .tutorialAnchor("storage.scanBarcode", setAccessibilityIdentifier: false)
                    .help("Scan Barcode, QR Label, or Open Scan Stand")
                }
                if let currentLocationObject {
                    ToolbarItem {
                        Menu {
                            Button {
                                editLocationTarget = currentLocationObject
                            } label: {
                                Label("Edit Location", systemImage: "pencil")
                            }
                            Button {
                                accessLocationTarget = currentLocationObject
                            } label: {
                                Label("Manage Access", systemImage: "lock.shield")
                            }
                            .accessibilityIdentifier("manageStorageAccessButton")
                            if let url = CupcakeScanPayloadParser.shareURL(
                                serverBaseURLString: appSession.baseURL?.absoluteString,
                                storageObjectServerID: currentLocationObject.serverID
                            ) {
                                Button {
                                    copyLink(url)
                                } label: {
                                    Label("Copy Share Link", systemImage: "link")
                                }
                                .accessibilityIdentifier("copyStorageLinkButton")
                            }
                            Button {
                                qrLabelLocationTarget = currentLocationObject
                            } label: {
                                Label("Print / Export QR Label", systemImage: "qrcode")
                            }
                            .accessibilityIdentifier("exportStorageQRButton")
                            if CupcakeNFCAvailability.isSupported {
                                Button {
                                    nfcLocationTarget = currentLocationObject
                                } label: {
                                    Label("Write NFC Tag", systemImage: "wave.3.right")
                                }
                                .accessibilityIdentifier("writeStorageNFCButton")
                            }
                        } label: {
                            Label("Location Options", systemImage: "ellipsis.circle")
                        }
                        .accessibilityIdentifier("storageLocationOptionsMenu")
                    }
                }
                ToolbarItem {
                    Menu {
                        Button {
                            isShowingNewLocationSheet = true
                        } label: {
                            Label("New Location", systemImage: "shippingbox")
                        }
                        .accessibilityIdentifier("newStorageLocationButton")
                        if currentLocationID != nil {
                            Button {
                                addReagentInitialBarcode = nil
                                isShowingAddReagentSheet = true
                            } label: {
                                Label("Add Reagent", systemImage: "flask")
                            }
                            .accessibilityIdentifier("addStoredReagentButton")
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                    .tutorialAnchor("storage.addReagent", setAccessibilityIdentifier: false)
                    .accessibilityIdentifier("storageAddMenu")
                }
            }
            .navigationDestination(for: UUID.self) { storedReagentClientID in
                StoredReagentDetailView(storedReagentClientID: storedReagentClientID, ontologyStore: ontologyStore)
            }
            .navigationDestination(item: $deepLinkedReagentClientID) { storedReagentClientID in
                StoredReagentDetailView(storedReagentClientID: storedReagentClientID, ontologyStore: ontologyStore)
            }
        } sidebarHeader: {
            VStack(spacing: 8) {
                TextField("Search locations", text: $locationSearchText)
                    .accessibilityLabel("Search locations")
                    .accessibilityIdentifier("storageLocationSearchField")
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                sectionPicker()
            }
        }
        .tutorialScreen(currentLocationID.map { "storageLocation:\($0)" } ?? "storageList")
        .sheet(isPresented: $isShowingAddReagentSheet) {
            if let currentLocationID {
                AddStoredReagentSheet(
                    storageObjectServerID: currentLocationID,
                    storageObjectName: pathStack.last?.name ?? "Storage",
                    initialBarcode: addReagentInitialBarcode
                )
            }
        }
        .sheet(isPresented: $isShowingNewLocationSheet) {
            EditStorageLocationSheet(parentServerID: currentLocationID)
        }
        .sheet(item: $editLocationTarget) { object in
            EditStorageLocationSheet(existingObject: object)
        }
        .sheet(item: $accessLocationTarget) { object in
            StorageAccessSheet(storageObject: object)
        }
        .sheet(item: $qrLabelLocationTarget) { object in
            QRLabelExportSheet(
                documentTitle: "QR Label: \(object.objectName)",
                filenameBase: "storage_\(object.serverID)_\(object.objectName)"
            ) { mode in
                [
                    CupcakeQRLabelSpec.forStorageLocation(
                        name: object.objectName,
                        objectType: object.objectType,
                        serverID: object.serverID,
                        breadcrumb: breadcrumbPath(for: object.serverID),
                        serverBaseURLString: appSession.baseURL?.absoluteString,
                        mode: mode
                    )
                ]
            }
        }
        .sheet(item: $nfcLocationTarget) { object in
            BindNFCTagSheet(
                title: "Bind NFC Tag",
                entityDescription: object.objectName
            ) { mode in
                CupcakeNDEFCodec.uriString(
                    forStorageObjectServerID: object.serverID,
                    serverBaseURLString: appSession.baseURL?.absoluteString,
                    mode: mode
                )
            }
        }
        .sheet(isPresented: $isShowingBarcodeScanner) {
            BarcodeScannerSheet(title: "Scan Barcode or QR Label") { payload in
                Task { await handleScannedPayload(payload) }
            }
        }
        .sheet(isPresented: $isShowingSimulatedScanner, onDismiss: {
            guard let code = simulatedScanBarcode else { return }
            simulatedScanBarcode = nil
            appSession.reportSimulatedTutorialAction("scanned barcode \(code)")
            Task { await handleScannedPayload(code) }
        }) {
            TutorialSimulatedScannerSheet(labels: TutorialSimulatedLabel.labels(for: allStoredReagents)) { code in
                simulatedScanBarcode = code
            }
        }
        .sheet(isPresented: $isShowingScanStand) {
            ContinuousScanStandSheet(
                title: "Inventory Scan Stand",
                statusText: scanStandStatusText,
                unmatchedBarcode: scanStandUnmatchedBarcode,
                onScan: { payload in
                    Task { await handleScanStandPayload(payload) }
                },
                onRegisterNewReagent: currentLocationID != nil ? { code in
                    isShowingScanStand = false
                    addReagentInitialBarcode = code
                    scanStandUnmatchedBarcode = nil
                    isShowingAddReagentSheet = true
                } : nil,
                onBindExistingReagent: { code in
                    isShowingScanStand = false
                    scanStandUnmatchedBarcode = nil
                    bindBarcodeTarget = code
                },
                bannerContent: { EmptyView() }
            )
        }
        .sheet(
            isPresented: Binding(
                get: { bindBarcodeTarget != nil },
                set: { if !$0 { bindBarcodeTarget = nil } }
            )
        ) {
            if let code = bindBarcodeTarget {
                BindBarcodeToReagentSheet(barcode: code) { bound in
                    bindBarcodeTarget = nil
                    copiedLinkMessage = "Bound \(code) to \(bound.reagentName ?? "reagent")"
                    Task {
                        try? await Task.sleep(for: .seconds(2.5))
                        copiedLinkMessage = nil
                    }
                }
            }
        }
        .alert("Couldn't delete location", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(
            "No Reagent Found for Barcode",
            isPresented: Binding(
                get: { unmatchedScannedBarcode != nil },
                set: { if !$0 { unmatchedScannedBarcode = nil } }
            )
        ) {
            if currentLocationID != nil, let code = unmatchedScannedBarcode {
                Button("Add Reagent with Barcode") {
                    addReagentInitialBarcode = code
                    unmatchedScannedBarcode = nil
                    isShowingAddReagentSheet = true
                }
            }
            if let code = unmatchedScannedBarcode {
                Button("Bind to Existing Reagent") {
                    bindBarcodeTarget = code
                    unmatchedScannedBarcode = nil
                }
            }
            Button("OK", role: .cancel) {
                unmatchedScannedBarcode = nil
            }
        } message: {
            if let code = unmatchedScannedBarcode {
                if currentLocationID != nil {
                    Text("No cached reagent matched barcode \"\(code)\". Would you like to register a new reagent in \(pathStack.last?.name ?? "this location")?")
                } else {
                    Text("No cached reagent matched barcode \"\(code)\". Open a storage location to register a new reagent with this barcode.")
                }
            }
        }
        .onChange(of: pathStack) { _, newValue in
            appSession.isShowingPushedDetail = newValue.count > 1 && horizontalSizeClass == .compact
        }
        .onAppear {
            appSession.isShowingPushedDetail = pathStack.count > 1 && horizontalSizeClass == .compact
            Task { await handlePendingDeepLinkIfNeeded() }
        }
        .onChange(of: appSession.pendingInventoryDeepLink) { _, _ in
            Task { await handlePendingDeepLinkIfNeeded() }
        }
    }

    private func enterLocation(_ object: CachedStorageObject) {
        pathStack.append(BreadcrumbSegment(id: object.serverID, name: object.objectName))
    }

    private func navigateToStorageServerID(_ storageServerID: Int64) {
        let byID = Dictionary(uniqueKeysWithValues: allStorageObjects.map { ($0.serverID, $0) })
        guard var cursor = byID[storageServerID] else { return }
        var chain: [CachedStorageObject] = [cursor]
        var visited: Set<Int64> = [cursor.serverID]
        while let parentID = cursor.storedAtServerID, !visited.contains(parentID), let parent = byID[parentID] {
            visited.insert(parentID)
            chain.append(parent)
            cursor = parent
        }
        pathStack = [BreadcrumbSegment(id: nil, name: "Storage")] + chain.reversed().map {
            BreadcrumbSegment(id: $0.serverID, name: $0.objectName)
        }
    }

    private func openStoredReagentByServerID(_ serverID: Int64, storageHint: Int64?) async {
        var matched = allStoredReagents.first(where: { $0.serverID == serverID })
        if matched == nil, appSession.isAuthenticated {
            _ = try? await appSession.makeSyncServices().inventorySync.fetchStoredReagent(serverID: serverID)
            matched = try? modelContext.fetch(
                FetchDescriptor<CachedStoredReagent>(predicate: #Predicate { $0.serverID == serverID })
            ).first
        }
        if let matched {
            openStoredReagent(matched, storageServerID: matched.storageObjectServerID ?? storageHint)
        } else if let storageHint {
            navigateToStorageServerID(storageHint)
        }
    }

    private func openStoredReagent(_ reagent: CachedStoredReagent, storageServerID: Int64?) {
        if horizontalSizeClass != .compact, let storageServerID {
            navigateToStorageServerID(storageServerID)
        }
        deepLinkedReagentClientID = reagent.clientID
    }

    private func handlePendingDeepLinkIfNeeded() async {
        guard let pending = appSession.pendingInventoryDeepLink else { return }
        switch pending {
        case .storedReagent(let serverID, let storageID):
            _ = appSession.consumeInventoryDeepLink()
            await openStoredReagentByServerID(serverID, storageHint: storageID)
        case .storageObject(let serverID):
            _ = appSession.consumeInventoryDeepLink()
            navigateToStorageServerID(serverID)
        case .instrument:
            break
        }
    }

    private func handleScannedPayload(_ raw: String) async {
        guard let payload = CupcakeScanPayloadParser.parse(raw) else { return }
        switch payload {
        case .storedReagent(let serverID, let storageID):
            await openStoredReagentByServerID(serverID, storageHint: storageID)
        case .storageObject(let serverID):
            navigateToStorageServerID(serverID)
        case .instrument(let serverID):
            appSession.routeInventoryDeepLink(.instrument(serverID: serverID))
        case .barcode(let code):
            let exactMatches = allStoredReagents.filter {
                $0.barcode?.caseInsensitiveCompare(code) == .orderedSame
            }
            if exactMatches.count == 1, let only = exactMatches.first {
                openStoredReagent(only, storageServerID: only.storageObjectServerID)
            } else if exactMatches.count > 1 {
                reagentSearchText = code
                includeSubStorage = true
            } else {
                reagentSearchText = code
                includeSubStorage = true
                unmatchedScannedBarcode = code
            }
        case .sessionAnnotation, .benchAction:
            break
        }
    }

    private func handleScanStandPayload(_ raw: String) async {
        guard let payload = CupcakeScanPayloadParser.parse(raw) else { return }
        scanStandUnmatchedBarcode = nil
        switch payload {
        case .storedReagent(let serverID, let storageID):
            isShowingScanStand = false
            await openStoredReagentByServerID(serverID, storageHint: storageID)
        case .storageObject(let serverID):
            isShowingScanStand = false
            navigateToStorageServerID(serverID)
        case .instrument(let serverID):
            isShowingScanStand = false
            appSession.routeInventoryDeepLink(.instrument(serverID: serverID))
        case .barcode(let code):
            let exactMatches = allStoredReagents.filter {
                $0.barcode?.caseInsensitiveCompare(code) == .orderedSame
            }
            if exactMatches.count == 1, let only = exactMatches.first {
                scanStandStatusText = "Matched: \(only.reagentName ?? "Reagent") (\(only.currentQuantity.formatted()) \(only.reagentUnit ?? ""))"
                isShowingScanStand = false
                openStoredReagent(only, storageServerID: only.storageObjectServerID)
            } else if exactMatches.count > 1 {
                scanStandStatusText = "Found \(exactMatches.count) reagents with barcode \(code)"
                isShowingScanStand = false
                reagentSearchText = code
                includeSubStorage = true
            } else {
                scanStandStatusText = "No reagent matched \(code)"
                scanStandUnmatchedBarcode = code
            }
        case .sessionAnnotation, .benchAction:
            scanStandStatusText = "Bench action cards work inside Bench Mode"
        }
    }

    private func copyLink(_ url: URL) {
        PlatformClipboard.copy(url.absoluteString)
        copiedLinkMessage = "Share link copied to clipboard"
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            copiedLinkMessage = nil
        }
    }

    private func deleteLocation(_ object: CachedStorageObject) async {
        do {
            try await appSession.makeSyncServices().inventorySync.deleteStorageObject(serverID: object.serverID)
            modelContext.delete(object)
            try? modelContext.save()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}
