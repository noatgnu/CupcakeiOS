import XCTest

#if os(iOS)
import UIKit

final class CupcakeManualStepsUITests: XCTestCase {
    private let baseURL = "http://127.0.0.1:8003/api/v1/"
    private let sdrfFixturePath = "/Users/toanphung/Documents/GitHub/cupcake-webgui/provision/client-tests/examples/PXD019185_PXD018883.sdrf.tsv"

    private struct ManualShotEntry: Encodable {
        let lineup: String
        let name: String
        let caption: String
    }

    private var captions: [String: ManualShotEntry] = [:]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        if !captions.isEmpty {
            let data = try! JSONEncoder().encode(captions)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
            attachment.name = "captions"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        super.tearDown()
    }

    @MainActor
    func testCaptureIOSManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        captureProtocols(in: app)
        captureSessions(in: app)
        captureJobs(in: app)
        captureInventory(in: app)
    }

    @MainActor
    func testCaptureBackupManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-seed-backup-demo"]
        app.launch()

        let banner = findStaticText(containing: "Restored Offline:", in: app)
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "backup-01-restored-banner",
            caption: "A restored offline notebook opens isolated with a banner confirming nothing is sent to a server.",
            in: app
        )

        let settingsButton = firstExisting(app.buttons["settingsButton"], app.navigationBars.buttons["Settings"])
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(settingsButton)

        let backupItem = firstExisting(
            app.buttons["settingsSidebarItem_backup"],
            app.staticTexts["settingsSidebarItem_backup"],
            app.cells["settingsSidebarItem_backup"],
            app.staticTexts["Backup & Restore"]
        )
        XCTAssertTrue(backupItem.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(backupItem)
        XCTAssertTrue(waitForTextAppearing("Active Restored Offline Notebook", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "backup-02-settings",
            caption: "Settings > Backup & Restore shows active restored metadata, excluded attachments, paused changes, export, and recovery controls.",
            in: app
        )

        let reconcileButton = app.buttons["reconcileRestoredNotebookButton"]
        scrollDownUntilVisible(reconcileButton, in: app)
        XCTAssertTrue(reconcileButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(reconcileButton)
        XCTAssertTrue(waitForTextAppearing("Server Identity Check", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "backup-05-reconcile-sheet",
            caption: "Reconnect & Reconcile checks server identity and lets you review, opt in, or discard each paused operation.",
            in: app
        )
        waitUntilHittableAndTap(app.navigationBars.buttons["Cancel"])
        Thread.sleep(forTimeInterval: 0.4)

        let exportButton = app.buttons["exportBackupButton"]
        scrollDownUntilVisible(exportButton, in: app)
        XCTAssertTrue(exportButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(exportButton)
        XCTAssertTrue(waitForTextAppearing("Export Encrypted Backup", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "backup-03-export-sheet",
            caption: "Export Encrypted Backup asks for a passphrase and verifies decryption and SHA-256 hashes before saving off-device.",
            in: app
        )
        waitUntilHittableAndTap(app.navigationBars.buttons["Cancel"])
        Thread.sleep(forTimeInterval: 0.4)

        let restoreButton = app.buttons["restoreBackupButton"]
        scrollDownUntilVisible(restoreButton, in: app)
        XCTAssertTrue(restoreButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(restoreButton)
        XCTAssertTrue(waitForTextAppearing("Restore Encrypted Backup", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "backup-04-restore-sheet",
            caption: "Restore Encrypted Backup opens a .cupcakebackup file as a separate offline notebook without touching existing data.",
            in: app
        )
        waitUntilHittableAndTap(app.navigationBars.buttons["Cancel"])
    }

    @MainActor
    func testCaptureProtocolAndSessionManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)
        captureProtocols(in: app)
        captureSessions(in: app)
    }

    @MainActor
    func testCaptureProjectHistoryManualSteps() async throws {
        let fixture = ManualProjectHistoryFixture(baseURL: baseURL)
        addTeardownBlock { await fixture.cleanUp() }
        try await fixture.prepare()

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)
        openTab("Jobs", in: app)
        let job = app.descendants(matching: .any).matching(identifier: "jobRow_\(fixture.jobName)").firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(job)
        XCTAssertTrue(app.buttons["jobProjectPicker"].waitForExistence(timeout: 10))
        XCTAssertTrue(waitForTextAppearing(fixture.projectName, in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "job-project-assignment", caption: "The job belongs to the same project as the session.", in: app)

        let openEditor = app.buttons["openMetadataEditorButton"]
        scrollDownUntilVisible(openEditor, in: app)
        XCTAssertTrue(openEditor.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(openEditor)
        let groupedSegment = app.segmentedControls["metadataTableViewModePicker"].buttons["Grouped"]
        if groupedSegment.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(groupedSegment)
        }
        let column = app.buttons["metadataTableListRow_\(fixture.columnName)"]
        scrollDownUntilVisible(column, in: app)
        XCTAssertTrue(column.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(column)
        let editor = app
        let suggestion = editor.buttons["projectSessionAnnotationValue_\(fixture.suggestedValue)"]
        scrollDownUntilVisible(suggestion, in: app)
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "job-project-suggestions", caption: "Project Session Annotations offers the organism value from the session.", in: app)
        waitUntilHittableAndTap(suggestion)
        waitUntilHittableAndTap(editor.buttons["saveMetadataValueButton"])
        XCTAssertTrue(waitForTextAppearing(fixture.suggestedValue, in: app, timeout: 10))
        let saved = try await fixture.savedValue()
        XCTAssertEqual(saved, fixture.suggestedValue)
        captureScreenshot(lineup: "steps-ios", name: "job-project-suggestion-saved", caption: "The job metadata shows the organism value after saving.", in: app)
    }

    @MainActor
    func testCaptureMissingRecordManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-seed-missing-resources"]
        app.launch()
        let offline = app.buttons["continueOfflineButton"]
        XCTAssertTrue(offline.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(offline)
        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_Missing references job").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(jobRow)
        let instrumentBadge = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Retired Q Exactive · Missing")).firstMatch
        XCTAssertTrue(instrumentBadge.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "missing-record-badge",
            caption: "A deleted project and instrument keep their names with a Missing badge. Tap the badge to see why.",
            in: app
        )
        waitUntilHittableAndTap(instrumentBadge)
        XCTAssertTrue(findStaticText(containing: "no longer available to you", in: app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testCaptureNotebookView() throws {
        let lineup = UIDevice.current.userInterfaceIdiom == .pad ? "gui-ipados" : "steps-ios"
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-seed-notebook-session"]
        app.launch()
        let offline = app.buttons["continueOfflineButton"]
        XCTAssertTrue(offline.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(offline)
        openTab("Protocols", in: app)
        let protocolRow = findStaticText(containing: "Expression and purification of Rab10", in: app)
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(protocolRow)
        let section = findStaticText(containing: "Overnight culture", in: app)
        XCTAssertTrue(section.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(section)
        let firstStep = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "stepRow_")).firstMatch
        XCTAssertTrue(firstStep.waitForExistence(timeout: 10))
        if lineup == "steps-ios" {
            captureScreenshot(lineup: lineup, name: "rab10-protocol-section", caption: "The Overnight culture section of the Rab10 protocol.", in: app)
        }
        waitUntilHittableAndTap(firstStep)
        XCTAssertTrue(waitForTextAppearing("LB broth medium", in: app, timeout: 10))
        captureScreenshot(lineup: lineup, name: "rab10-protocol-step", caption: "The step details show the resolved templates and the linked reagent.", in: app)
        popBackToTabs(in: app)
        openTab("Sessions", in: app)

        let session = findStaticText(containing: "Rab10 Expression and Purification", in: app)
        XCTAssertTrue(session.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(session)

        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        CupcakeUITestHelpers.setSessionViewOption("sessionNotebookToggle", isOn: true, in: app)
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 10))
        let visibleLists = (0..<app.collectionViews.count)
            .map { app.collectionViews.element(boundBy: $0) }
            .filter { $0.frame.minX >= 0 && !$0.frame.isEmpty }
        let notebookList = visibleLists.max { $0.frame.width < $1.frame.width } ?? app.collectionViews.firstMatch
        let firstNote = findStaticText(containing: "Selected an isolated colony", in: app)
        for _ in 0..<8 where !(firstNote.exists && firstNote.isHittable) {
            notebookList.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(waitForTextAppearing("Selected an isolated colony", in: app, timeout: 10))
        for _ in 0..<3 {
            notebookList.swipeDown(velocity: .fast)
        }
        for identifier in ["notebookSectionHeading", "notebookStepHeading", "notebookAnnotationsHeading"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: identifier).firstMatch.waitForExistence(timeout: 5))
        }
        let instruction = findStaticText(containing: "LB broth medium", in: app)
        XCTAssertTrue(instruction.waitForExistence(timeout: 5))
        let renderedInstruction = [instruction.label, instruction.value as? String ?? ""].joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        XCTAssertTrue(renderedInstruction.contains("300 mL LB broth medium"))
        captureScreenshot(lineup: lineup, name: "rab10-notebook", caption: "Notebook View shows the protocol and annotations together.", in: app)

        let addButtons = app.buttons.matching(identifier: "addStepAnnotationButton")
        let screen = app.windows.firstMatch.frame
        func visibleAddButton() -> XCUIElement? {
            for index in 0..<addButtons.count {
                let candidate = addButtons.element(boundBy: index)
                let frame = candidate.frame
                guard !frame.isEmpty, screen.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
                if candidate.isHittable { return candidate }
            }
            return nil
        }
        var add = visibleAddButton()
        for _ in 0..<10 where add == nil {
            app.swipeUp()
            add = visibleAddButton()
        }
        guard let add else {
            XCTFail("An on-screen Add to Step button should be reachable")
            return
        }
        waitUntilHittableAndTap(add)

        let text = app.buttons["annotationKind_text"]
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["annotationKind_photo"].exists)
        let destination = app.descendants(matching: .any).matching(identifier: "annotationDestination").firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        let destinationText = [destination.label, destination.value as? String ?? ""].joined(separator: " ")
        XCTAssertTrue(destinationText.contains("Overnight culture"))
        XCTAssertTrue(destinationText.contains("300 mL LB broth medium"))
        captureScreenshot(lineup: lineup, name: "rab10-notebook-add", caption: "The annotation picker shows the target step above the tools.", in: app)

        waitUntilHittableAndTap(text)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "noteTextField").firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(destination.exists)
        waitUntilHittableAndTap(app.navigationBars["Add Note"].buttons["Cancel"])
        XCTAssertTrue(destination.waitForNonExistence(timeout: 5))
        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        CupcakeUITestHelpers.setSessionViewOption("sessionNotebookToggle", isOn: false, in: app)
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
    }

    @MainActor
    func testCaptureFavouritesManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        captureFavourites(in: app)
    }

    @MainActor
    func testCaptureStorageParityManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        captureStorageParity(in: app)
    }

    @MainActor
    func testCaptureTimersManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        captureTimers(in: app)
    }

    @MainActor
    func testCaptureBenchModeManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        captureBenchMode(in: app)
    }

    @MainActor
    func testCaptureBenchSLMManualSteps() throws {
        let outDir = URL(fileURLWithPath: "/tmp/cupcake_slm_shots_ios", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "-cupcake.benchSLMEnabled", "YES"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let openBenchButton = app.buttons["openBenchModeButton"]
        if openBenchButton.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(openBenchButton)
        } else {
            tapOverflowItem("Bench Mode", identifier: "openBenchModeButton", in: app)
        }
        XCTAssertTrue(app.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        moveBenchToTimedStep(in: app)
        Thread.sleep(forTimeInterval: 0.5)

        let verbosityMenu = app.buttons["benchVerbosityMenu"]
        XCTAssertTrue(verbosityMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(verbosityMenu)
        XCTAssertTrue(waitForTextAppearing("Free-Form SLM Narration", in: app, timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-04-controls-menu",
            caption: "Switch audio feedback verbosity, toggle on-device wake word, enable experimental SLM narration, or open Scan Stand and NFC directly inside Bench Mode.",
            in: app
        )
        try app.screenshot().pngRepresentation.write(to: outDir.appendingPathComponent("bench-04-controls-menu.png"))

        let slmMenuToggle = firstExisting(
            app.buttons["benchMenuSLMToggle"],
            app.switches["benchMenuSLMToggle"],
            app.buttons["Free-Form SLM Narration (Experimental)"]
        )
        XCTAssertTrue(slmMenuToggle.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.72)).tap()
        Thread.sleep(forTimeInterval: 0.4)
        Thread.sleep(forTimeInterval: 0.4)

        let commandField = app.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        let narration = "Used 60 mg/L of Kanamycin Monosulphate instead of 50, OD was 0.8, starting incubation at 37 degrees."
        replaceText(in: commandField, with: narration, in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])

        let confirmButton = app.buttons["benchConfirmButton"]
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 15))
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let dragEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
        dragStart.press(forDuration: 0.05, thenDragTo: dragEnd)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-10-slm-proposal",
            caption: "Experimental on-device SLM breaks free-form multi-clause narration into a reviewable checklist of reagent deductions, variations, notes, and timers with the verbatim transcript preserved.",
            in: app
        )
        try app.screenshot().pngRepresentation.write(to: outDir.appendingPathComponent("bench-10-slm-proposal.png"))

        if app.buttons["benchCancelButton"].waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(app.buttons["benchCancelButton"])
            Thread.sleep(forTimeInterval: 0.4)
        }
        waitUntilHittableAndTap(app.buttons["closeBenchModeButton"])
        Thread.sleep(forTimeInterval: 0.6)
        popBackToTabs(in: app)

        let settingsButton = firstExisting(app.buttons["settingsButton"], app.navigationBars.buttons["Settings"])
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(settingsButton)
        let transcriptionRow = firstExisting(
            app.buttons["settingsSidebarItem_transcription"],
            app.staticTexts["Transcription"],
            app.cells["settingsSidebarItem_transcription"]
        )
        scrollDownUntilVisible(transcriptionRow, in: app)
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        let slmToggle = firstExisting(app.switches["enableBenchSLMToggle"], app.buttons["enableBenchSLMToggle"])
        scrollDownUntilVisible(slmToggle, in: app)
        XCTAssertTrue(slmToggle.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-05-settings",
            caption: "Settings > Transcription configures the offline sherpa-onnx wake-word model, experimental on-device SLM narration, Bench Action QR Deck export, and custom vocabulary.",
            in: app
        )
        try app.screenshot().pngRepresentation.write(to: outDir.appendingPathComponent("bench-05-settings.png"))
    }

    @MainActor
    func testCaptureScanStandAndQRManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Inventory", in: app)
        let freezerRow = app.buttons["storageLocationRow_Proteomics Freezer"]
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(freezerRow)
        Thread.sleep(forTimeInterval: 0.6)

        let reagentRow = app.buttons["storedReagentRow_Trypsin Gold (MS Grade)"]
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(reagentRow)

        let moreMenu = app.buttons["storedReagentMoreMenu"]
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)

        let exportQRButton = app.buttons["exportStoredReagentQRButton"]
        XCTAssertTrue(exportQRButton.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(exportQRButton)

        XCTAssertTrue(app.buttons["printQRLabelPDFButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)

        var reagentQRPayload = "cupcake://action/next-step"
        for textElement in app.staticTexts.allElementsBoundByIndex {
            let label = textElement.label
            if label.contains("reagentId=") || label.hasPrefix("cupcake://reagent/") {
                reagentQRPayload = label
                break
            }
        }

        captureScreenshot(
            lineup: "steps-ios",
            name: "storage-11-qr-label",
            caption: "Print or export QR labels for a stored reagent in Web Share URL or compact offline cupcake:// URI format, with selectable copies per US Letter sheet.",
            in: app
        )
        waitUntilHittableAndTap(app.buttons["closeQRLabelExportButton"])
        popBackToTabs(in: app)

        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let openBenchButton = app.buttons["openBenchModeButton"]
        if openBenchButton.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(openBenchButton)
        } else {
            tapOverflowItem("Bench Mode", identifier: "openBenchModeButton", in: app)
        }

        let scanStandButton = app.buttons["benchScanStandButton"]
        XCTAssertTrue(scanStandButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(scanStandButton)

        let manualField = app.textFields["scanStandManualPayloadField"]
        XCTAssertTrue(manualField.waitForExistence(timeout: 10))
        replaceText(in: manualField, with: "cupcake://action/next-step", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["scanStandManualSubmitButton"])
        Thread.sleep(forTimeInterval: 0.5)

        replaceText(in: manualField, with: reagentQRPayload, in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["scanStandManualSubmitButton"])
        XCTAssertTrue(app.buttons.matching(identifier: "benchConfirmButton").firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)

        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-08-scan-stand",
            caption: "Bench Scan Stand continuously reads reagent labels and Bench Action QR cards with a 2.5-second cooldown, surfacing step-linked deduction confirmations inline.",
            in: app
        )
        waitUntilHittableAndTap(app.buttons["closeScanStandButton"])
        Thread.sleep(forTimeInterval: 0.4)
        revealBenchConfirmation(in: app)
        if app.buttons["benchCancelButton"].waitForExistence(timeout: 2) {
            waitUntilHittableAndTap(app.buttons["benchCancelButton"])
        }

        waitUntilHittableAndTap(app.buttons["closeBenchModeButton"])
        Thread.sleep(forTimeInterval: 0.6)
        popBackToTabs(in: app)
        let settingsButton = firstExisting(app.buttons["settingsButton"], app.navigationBars.buttons["Settings"])
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(settingsButton)
        let transcriptionRow = firstExisting(
            app.buttons["settingsSidebarItem_transcription"],
            app.staticTexts["Transcription"],
            app.cells["settingsSidebarItem_transcription"]
        )
        scrollDownUntilVisible(transcriptionRow, in: app)
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        let qrDeckButton = app.buttons["exportBenchQRDeckSettingsButton"]
        scrollDownUntilVisible(qrDeckButton, in: app)
        XCTAssertTrue(qrDeckButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(qrDeckButton)

        XCTAssertTrue(app.buttons["printQRLabelPDFButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-09-qr-deck",
            caption: "Print or share the 8-card Bench Action QR Deck PDF for zero-battery, noise-immune control in Bench Scan Stand.",
            in: app
        )
        waitUntilHittableAndTap(app.buttons["closeQRLabelExportButton"])
    }

    @MainActor
    func testCaptureBenchBLEManualSteps() throws {
        let outDir = URL(fileURLWithPath: "/tmp/cupcake_ble_shots_ios", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launchEnvironment["CUPCAKE_UI_TEST_BLE_SIM_PAYLOAD"] = "BLE pH/Temp Sensor|pH 7.42, 23.4 C"
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let openBenchButton = app.buttons["openBenchModeButton"]
        if openBenchButton.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(openBenchButton)
        } else {
            tapOverflowItem("Bench Mode", identifier: "openBenchModeButton", in: app)
        }
        XCTAssertTrue(app.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        moveBenchToTimedStep(in: app)
        Thread.sleep(forTimeInterval: 0.5)

        let commandField = app.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        replaceText(in: commandField, with: "Connect sensor", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])

        let logSnapshotButton = app.buttons["bleLogSnapshotButton"]
        XCTAssertTrue(logSnapshotButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-11-ble-sensors",
            caption: "BLE Lab Sensors connects directly to standard Bluetooth SIG and serial UART lab instruments, displaying live stability-badged readings, snapshot logging, continuous stream recording, and CSV export.",
            in: app
        )
        try app.screenshot().pngRepresentation.write(to: outDir.appendingPathComponent("bench-11-ble-sensors.png"))

        waitUntilHittableAndTap(logSnapshotButton)
        Thread.sleep(forTimeInterval: 0.5)
        waitUntilHittableAndTap(app.buttons["closeBLESensorSheetButton"])
        XCTAssertTrue(app.buttons["benchQuickLogBLEButton"].waitForExistence(timeout: 10))
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let dragEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        dragStart.press(forDuration: 0.05, thenDragTo: dragEnd)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-12-ble-live-logged",
            caption: "Connected BLE instruments appear in Bench Mode's live status card with a one-tap Log button, writing timestamped readings offline to the active step's notes and command audit trail.",
            in: app
        )
        try app.screenshot().pngRepresentation.write(to: outDir.appendingPathComponent("bench-12-ble-live-logged.png"))
    }

    @MainActor
    func testCaptureBenchWatchManualSteps() throws {
        let outDir = URL(fileURLWithPath: "/tmp/cupcake_watch_shots_ios", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Sessions", in: app)
        let sessionRows = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Rab10 Prep, Batch 12"))
        XCTAssertTrue(sessionRows.firstMatch.waitForExistence(timeout: 15))
        var openedSessionWithSteps = false
        for index in 0..<sessionRows.count {
            waitUntilHittableAndTap(sessionRows.element(boundBy: index))
            if waitForTextAppearing("Using a 200", in: app, timeout: 5) {
                openedSessionWithSteps = true
                break
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(sessionRows.firstMatch.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(openedSessionWithSteps, "One Rab10 Prep, Batch 12 session should have the protocol attached")

        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        CupcakeUITestHelpers.setSessionViewOption("pinSessionToWatchToggle", isOn: true, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-13-watch-pin-ios",
            caption: "Pin up to 3 sessions from View Options in Session Detail so they stay cached on Apple Watch alongside your most recently opened Bench Mode session.",
            in: app
        )
        try app.screenshot().pngRepresentation.write(to: outDir.appendingPathComponent("bench-13-watch-pin-ios.png"))
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
        let openBenchButton = app.buttons["openBenchModeButton"]
        XCTAssertTrue(openBenchButton.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(openBenchButton)
        XCTAssertTrue(app.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        moveBenchToTimedStep(in: app)
        Thread.sleep(forTimeInterval: 0.4)

        let controlsMenu = app.buttons["benchVerbosityMenu"]
        XCTAssertTrue(controlsMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(controlsMenu)
        let syncWatchItem = firstExisting(app.buttons["benchMenuSyncWatchButton"], app.buttons["Sync to Apple Watch"])
        XCTAssertTrue(syncWatchItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(syncWatchItem)
        Thread.sleep(forTimeInterval: 0.3)
    }

    @MainActor
    func testCaptureBenchOCRManualSteps() throws {
        let fixturesDir = "/Users/toanphung/iOSProject/Cupcake/Packages/CupcakeKit/Tests/CupcakeTranscriptionTests/Fixtures"
        let outDir = URL(fileURLWithPath: "/tmp/cupcake_ocr_shots_ios", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let staticB64 = try Data(contentsOf: URL(fileURLWithPath: "\(fixturesDir)/ph_temp_static.png")).base64EncodedString()
        let streamB64 = try Data(contentsOf: URL(fileURLWithPath: "\(fixturesDir)/titration_ph_20s.mp4")).base64EncodedString()

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launchEnvironment["CUPCAKE_UI_TEST_OCR_STATIC_B64"] = staticB64
        app.launchEnvironment["CUPCAKE_UI_TEST_OCR_STREAM_B64"] = streamB64
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let openBenchButton = app.buttons["openBenchModeButton"]
        if openBenchButton.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(openBenchButton)
        } else {
            tapOverflowItem("Bench Mode", identifier: "openBenchModeButton", in: app)
        }

        let commandField = app.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        replaceText(in: commandField, with: "Read pH", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])

        let readDisplayButton = app.buttons["benchOCRReadDisplayButton"]
        XCTAssertTrue(readDisplayButton.waitForExistence(timeout: 10))
        scrollDownUntilVisible(readDisplayButton, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        waitUntilHittableAndTap(readDisplayButton)

        let saveStaticButton = app.buttons["benchOCRSaveStaticButton"]
        XCTAssertTrue(saveStaticButton.waitForExistence(timeout: 15))
        scrollDownUntilVisible(saveStaticButton, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        let staticShot = app.screenshot()
        try staticShot.pngRepresentation.write(to: outDir.appendingPathComponent("bench-06-ocr-static.png"))
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-06-ocr-static",
            caption: "Static Display OCR frames multiple readout regions (pH and Temp), parses numeric values and units on-device, and saves both the reading note and cropped proof image.",
            in: app
        )

        let closeOCRButton = app.buttons["Close"]
        XCTAssertTrue(closeOCRButton.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(closeOCRButton)
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        replaceText(in: commandField, with: "Record pH", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])

        let analyzeButton = app.buttons["benchOCRAnalyzeVideoButton"]
        XCTAssertTrue(analyzeButton.waitForExistence(timeout: 10))
        scrollDownInLowerHalf(untilVisible: analyzeButton, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        waitUntilHittableAndTap(analyzeButton)

        let saveStreamButton = app.buttons["benchOCRSaveStreamButton"]
        XCTAssertTrue(saveStreamButton.waitForExistence(timeout: 90))
        scrollDownInLowerHalf(untilVisible: saveStreamButton, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        let streamShot = app.screenshot()
        try streamShot.pngRepresentation.write(to: outDir.appendingPathComponent("bench-07-ocr-stream.png"))
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-07-ocr-stream",
            caption: "Continuous Stream OCR records or analyzes video at configurable intervals, filters LCD/LED flicker, and saves synchronized WebVTT captions with CSV export.",
            in: app
        )
    }

    @MainActor
    func testCaptureDeviceDownloadsManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-downloads"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        let settingsButton = firstExisting(app.buttons["settingsButton"], app.navigationBars.buttons["Settings"])
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        let anySettingsItem = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "settingsSidebarItem_")).firstMatch
        for _ in 0..<3 where !anySettingsItem.exists {
            waitUntilHittableAndTap(settingsButton)
            _ = anySettingsItem.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(anySettingsItem.exists, "Settings should open")
        let transcriptionRow = firstExisting(
            app.buttons["settingsSidebarItem_transcription"],
            app.staticTexts["Transcription"],
            app.cells["settingsSidebarItem_transcription"]
        )
        scrollDownUntilVisible(transcriptionRow, in: app)
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)

        let downloadButton = app.buttons["downloadWakeWordModelButton"]
        let deleteButton = app.buttons["deleteWakeWordModelButton"]
        scrollDownUntilVisible(downloadButton.exists ? downloadButton : deleteButton, in: app)
        if deleteButton.exists {
            waitUntilHittableAndTap(deleteButton)
            XCTAssertTrue(downloadButton.waitForExistence(timeout: 10))
        }
        waitUntilHittableAndTap(downloadButton)
        let inlineStatus = app.descendants(matching: .any)["wakeWordDownloadStatus"]
        XCTAssertTrue(inlineStatus.waitForExistence(timeout: 10), "Settings should show the queued wake-word download")

        let downloadsLink = firstExisting(app.buttons["deviceDownloadsLink"], app.cells["deviceDownloadsLink"])
        scrollUpUntilVisible(downloadsLink, in: app, maxSwipes: 8)
        XCTAssertTrue(downloadsLink.waitForExistence(timeout: 10), "Downloads on This Device should appear while a download is queued")
        captureScreenshot(lineup: "steps-ios", name: "downloads-01-settings", caption: "While a download is queued, Downloads on This Device appears at the top of Settings > Transcription.", in: app)
        waitUntilHittableAndTap(downloadsLink)

        let key = "wakeword:default"
        let status = app.staticTexts["deviceDownloadStatus_\(key)"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let statusText = { (status.value as? String ?? "") + status.label }
        XCTAssertTrue(statusText().contains("Paused"), "Expected Paused, got \(statusText())")
        captureScreenshot(lineup: "steps-ios", name: "downloads-02-list", caption: "Each download can be paused, resumed or cancelled, and large downloads wait for Wi-Fi unless you turn off Only on Wi-Fi.", in: app)

        let resume = app.buttons["resumeDeviceDownload_\(key)"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(resume)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: status)
        waitForExpectations(timeout: 120)

        let downloadsBack = app.navigationBars["Downloads on This Device"].buttons.element(boundBy: 0)
        XCTAssertTrue(downloadsBack.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(downloadsBack)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 10) || {
            scrollDownUntilVisible(deleteButton, in: app)
            return deleteButton.exists
        }(), "The wake-word model should be installed after the queued download finishes")
    }

    @MainActor
    func testCaptureDictationManualSteps() async throws {
        let fixture = ManualDictationTermsFixture(baseURL: baseURL)
        addTeardownBlock { await fixture.cleanUp() }
        try await fixture.removeAllTerms()
        try await fixture.removeDictationNotes()

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-transcription-queue"]
        app.launchEnvironment["CUPCAKE_UI_TEST_RECORDING_FIXTURE"] = "/Users/toanphung/iOSProject/Cupcake/Packages/CupcakeKit/Tests/CupcakeTranscriptionTests/Fixtures/dictation_fr_centrifuge.wav"
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        waitUntilHittableAndTap(app.buttons["projectsLink"])
        let projectRow = findStaticText(containing: "HEp-3 dormancy study", in: app)
        XCTAssertTrue(projectRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(projectRow)
        addDictationTerm("western blot", spokenForm: nil, scope: "project", in: app)
        captureScreenshot(lineup: "steps-ios", name: "dictation-02-project-terms", caption: "A project's Dictation Terms are shared with everyone in the project.", in: app)
        let projectBack = app.navigationBars["HEp-3 dormancy study"].buttons.element(boundBy: 0)
        XCTAssertTrue(projectBack.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(projectBack)
        let projectsDone = app.navigationBars["Projects"].buttons["Done"]
        XCTAssertTrue(projectsDone.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(projectsDone)
        popBackToTabs(in: app)

        openTab("Protocols", in: app)
        let protocolRow = findStaticText(containing: "Expression and purification of Rab10 (1-181)", in: app)
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(protocolRow)
        let protocolTermsButton = app.buttons["protocolDictationTermsButton"]
        XCTAssertTrue(protocolTermsButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(protocolTermsButton)
        addDictationTerm("SDS-PAGE", spokenForm: "s d s page", scope: "protocol", in: app)
        captureScreenshot(lineup: "steps-ios", name: "dictation-03-protocol-terms", caption: "Dictation Terms on a protocol are used in every session of that protocol.", in: app)
        waitUntilHittableAndTap(app.buttons["dictationTermsDoneButton"])
        popBackToTabs(in: app)

        openTab("Sessions", in: app)
        let sessionRows = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Rab10 Prep, Batch 12"))
        XCTAssertTrue(sessionRows.firstMatch.waitForExistence(timeout: 15))
        var openedSessionWithSteps = false
        for index in 0..<sessionRows.count {
            waitUntilHittableAndTap(sessionRows.element(boundBy: index))
            if waitForTextAppearing("Using a 200", in: app, timeout: 5) {
                openedSessionWithSteps = true
                break
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(sessionRows.firstMatch.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(openedSessionWithSteps, "One Rab10 Prep, Batch 12 session should have the protocol attached")
        let addAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        scrollDownUntilVisible(addAnnotationButton, in: app)
        waitUntilHittableAndTap(addAnnotationButton)
        recordQueuedDictationNote(translate: true, captureRecordSheet: true, in: app)
        scrollDownUntilVisible(addAnnotationButton, in: app)
        waitUntilHittableAndTap(addAnnotationButton)
        recordQueuedDictationNote(translate: false, captureRecordSheet: false, in: app)

        let status = app.staticTexts["deviceTranscriptionStatus"]
        let stepText = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", "Using a 200", "Using a 200")).firstMatch
        scrollUpUntilVisible(status, in: app, maxSwipes: 12)
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        scrollUpUntilVisible(stepText, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "dictation-05-queued", caption: "Both notes are saved. Each one shows its place in the on-device transcription queue, with Cancel.", in: app)

        let drained = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [drained], timeout: 300), .completed)
        let transcribed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "centrifug", "centrifug"))
        XCTAssertTrue(transcribed.firstMatch.waitForExistence(timeout: 20))
        scrollUpUntilVisible(stepText, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "dictation-06-transcribed", caption: "The transcripts fill in on their own once each note has been transcribed.", in: app)
        popBackToTabs(in: app)

        let settingsButton = firstExisting(app.buttons["settingsButton"], app.navigationBars.buttons["Settings"])
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(settingsButton)
        let transcriptionRow = firstExisting(
            app.buttons["settingsSidebarItem_transcription"],
            app.staticTexts["Transcription"],
            app.cells["settingsSidebarItem_transcription"]
        )
        scrollDownUntilVisible(transcriptionRow, in: app)
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        addDictationTerm("LRRK2", spokenForm: "lark two", scope: "global", in: app)
        captureScreenshot(lineup: "steps-ios", name: "dictation-01-my-terms", caption: "My Dictation Terms in Settings > Transcription, with a spoken form under Said as.", in: app)
    }

    @MainActor
    func testCaptureSessionAnnotationsManualSteps() async throws {
        let fixture = ManualDictationTermsFixture(baseURL: baseURL)
        addTeardownBlock { await fixture.cleanUp() }
        try await fixture.removeDictationNotes()
        try await fixture.removeSessionDictationNotes()

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-transcription-queue"]
        app.launchEnvironment["CUPCAKE_UI_TEST_RECORDING_FIXTURE"] = "/Users/toanphung/iOSProject/Cupcake/Packages/CupcakeKit/Tests/CupcakeTranscriptionTests/Fixtures/dictation_fr_centrifuge.wav"
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Sessions", in: app)
        let sessionRows = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Rab10 Prep, Batch 12"))
        XCTAssertTrue(sessionRows.firstMatch.waitForExistence(timeout: 15))
        var openedSessionWithSteps = false
        for index in 0..<sessionRows.count {
            waitUntilHittableAndTap(sessionRows.element(boundBy: index))
            if waitForTextAppearing("Using a 200", in: app, timeout: 5) {
                openedSessionWithSteps = true
                break
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(sessionRows.firstMatch.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(openedSessionWithSteps, "One Rab10 Prep, Batch 12 session should have the protocol attached")

        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        let notesSegment = firstExisting(app.radioButtons["Notes"], app.buttons["Notes"])
        XCTAssertTrue(notesSegment.waitForExistence(timeout: 5))
        notesSegment.tap()
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)

        let addSessionAnnotation = app.buttons["addSessionAnnotationButton"]
        XCTAssertTrue(addSessionAnnotation.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(addSessionAnnotation)
        recordQueuedDictationNote(translate: false, captureRecordSheet: false, in: app)

        let status = app.staticTexts["deviceTranscriptionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "session-annotations-01-queued", caption: "A session audio note in Notes mode, saved straight away and waiting in the on-device transcription queue.", in: app)

        let drained = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [drained], timeout: 300), .completed)
        let transcribed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "centrifug", "centrifug"))
        XCTAssertTrue(transcribed.firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "session-annotations-02-transcribed", caption: "The transcript fills in under the session audio note when the device finishes.", in: app)

        let synced = try await fixture.waitForTranscribedSessionNote(containing: "centrifug")
        XCTAssertTrue(synced, "The session audio note should reach the server with its on-device transcript")
    }

    @MainActor
    func testCaptureJobNotesManualSteps() async throws {
        let jobName = "HEp-3 follow-up run"
        let fixture = ManualJobNotesFixture(baseURL: baseURL)
        let jobID = try await fixture.staffedJobID(named: jobName, labGroupFromJobNamed: "HEp-3 dormancy (PXD036453)")
        try await fixture.removeNotes(jobID: jobID)
        addTeardownBlock { try? await fixture.deleteJob(jobID: jobID) }

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-transcription-queue"]
        app.launchEnvironment["CUPCAKE_UI_TEST_RECORDING_FIXTURE"] = "/Users/toanphung/iOSProject/Cupcake/Packages/CupcakeKit/Tests/CupcakeTranscriptionTests/Fixtures/dictation_fr_centrifuge.wav"
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_\(jobName)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)

        let addNote = app.buttons["addJobNoteButton"]
        XCTAssertTrue(waitForTextAppearing("Lab Group", in: app, timeout: 15))
        scrollDownUntilVisible(addNote, in: app, maxSwipes: 10)
        XCTAssertTrue(addNote.waitForExistence(timeout: 5))
        chooseJobNoteRole("Requester", in: app)
        XCTAssertTrue(app.staticTexts["jobNotesEmpty"].waitForExistence(timeout: 5))
        scrollDownUntilVisible(addNote, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "job-notes-01-empty", caption: "Notes at the bottom of a job. Someone who is both the requester and assigned staff chooses which one they post as.", in: app)

        waitUntilHittableAndTap(addNote)
        let textKind = app.buttons["annotationKind_text"]
        XCTAssertTrue(textKind.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "job-notes-02-add", caption: "Add Note offers text, photos, video, sketches and audio recordings.", in: app)
        waitUntilHittableAndTap(textKind)
        let noteField = firstExisting(app.textViews["noteTextField"], app.textFields["noteTextField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(noteField)
        noteField.typeText("Samples are in the -80 freezer, rack B. Please run them with the 60 min gradient.")
        waitUntilHittableAndTap(app.buttons["saveNoteButton"])
        XCTAssertTrue(waitForTextAppearing("rack B", in: app, timeout: 15))

        scrollDownUntilVisible(addNote, in: app)
        chooseJobNoteRole("Core Staff", in: app)
        scrollDownUntilVisible(addNote, in: app)
        waitUntilHittableAndTap(addNote)
        recordQueuedDictationNote(translate: false, captureRecordSheet: false, in: app)

        let status = app.staticTexts["deviceTranscriptionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        let drained = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [drained], timeout: 300), .completed)
        let transcribed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "centrifug", "centrifug"))
        XCTAssertTrue(transcribed.firstMatch.waitForExistence(timeout: 20))
        scrollDownUntilVisible(addNote, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "job-notes-03-notes", caption: "The requester's note and the core staff recording, with its on-device transcript.", in: app)

        let saved = try await fixture.notes(jobID: jobID)
        XCTAssertEqual(saved.compactMap { $0["role"] as? String }.sorted(), ["staff", "user"])
    }

    @MainActor
    private func chooseJobNoteRole(_ option: String, in app: XCUIApplication) {
        let picker = app.buttons["jobNotePostingRolePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), app.debugDescription)
        waitUntilHittableAndTap(picker)
        let choice = app.buttons[option]
        XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
        waitUntilHittableAndTap(choice)
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@ OR label CONTAINS %@", option, option), object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 5), .completed, app.debugDescription)
    }

    @MainActor
    private func recordQueuedDictationNote(translate: Bool, captureRecordSheet: Bool, in app: XCUIApplication) {
        let audioKind = app.buttons["annotationKind_audio"]
        XCTAssertTrue(audioKind.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(audioKind)
        let languagePicker = app.buttons["spokenLanguagePicker"]
        XCTAssertTrue(languagePicker.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(languagePicker)
        let french = app.buttons["French (France)"]
        XCTAssertTrue(french.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(french)
        waitUntilHittableAndTap(app.buttons["startRecordingButton"])
        XCTAssertTrue(app.staticTexts["recordingReadyNote"].waitForExistence(timeout: 10))
        let translateToggle = app.switches["translateToEnglishToggle"]
        if translate, translateToggle.waitForExistence(timeout: 5) {
            scrollDownUntilVisible(translateToggle, in: app)
            translateToggle.switches.firstMatch.exists ? translateToggle.switches.firstMatch.tap() : translateToggle.tap()
        }
        if captureRecordSheet {
            app.staticTexts["recordingReadyNote"].swipeUp()
            Thread.sleep(forTimeInterval: 0.4)
            captureScreenshot(lineup: "steps-ios", name: "dictation-04-record", caption: "A recording ready in Record Audio Note. Save closes the sheet straight away and the note is transcribed in the background.", in: app)
        }
        let save = app.buttons["saveMediaAnnotationButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(save)
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed)
    }

    @MainActor
    private func addDictationTerm(_ text: String, spokenForm: String?, scope: String, in app: XCUIApplication) {
        let termField = app.textFields["newDictationTermField_\(scope)"]
        scrollDownUntilVisible(termField, in: app)
        XCTAssertTrue(termField.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(termField)
        termField.typeText(text)
        if let spokenForm {
            dismissKeyboardIfPresent(in: app)
            let spokenField = app.textFields["newDictationSpokenFormField_\(scope)"]
            for _ in 0..<3 {
                waitUntilHittableAndTap(spokenField)
                if spokenField.value(forKey: "hasKeyboardFocus") as? Bool == true { break }
                Thread.sleep(forTimeInterval: 0.4)
            }
            spokenField.typeText(spokenForm)
        }
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["addDictationTermButton_\(scope)"])
        let removeButton = app.buttons["removeDictationTermButton_\(text)"]
        XCTAssertTrue(removeButton.waitForExistence(timeout: 10))
        scrollDownUntilVisible(removeButton, in: app)
        Thread.sleep(forTimeInterval: 0.4)
    }

    @MainActor
    func testCaptureStandaloneSDRFManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let openSdrfButton = app.buttons["openLocalSdrfEditorButton"].firstMatch
        scrollDownUntilVisible(openSdrfButton, in: app, maxSwipes: 6)
        XCTAssertTrue(openSdrfButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(openSdrfButton)

        let newTemplateButton = app.buttons["newLocalSdrfFromTemplateButton"].firstMatch
        XCTAssertTrue(newTemplateButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-01-browser",
            caption: "The standalone SDRF Metadata Editor opens directly from the sign-in screen without signing in, letting you start from a bundled template or open a local TSV file.",
            in: app
        )

        waitUntilHittableAndTap(newTemplateButton)
        let createButton = app.buttons["confirmCreateTemplateSdrfButton"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-02-template",
            caption: "Bundled sdrf-pipelines templates let you create a validated SDRF table completely offline.",
            in: app
        )

        waitUntilHittableAndTap(createButton)
        let filterField = app.textFields["metadataTableColumnFilterField"].firstMatch
        XCTAssertTrue(filterField.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-03-editor",
            caption: "The standalone SDRF editor validates required cells offline and provides Export TSV and Attach to Job actions in the toolbar.",
            in: app
        )
    }

    @MainActor
    func testCaptureLocalSDRFAttachManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-sdrf-attach"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)
        openTab("Jobs", in: app)

        let localFilesButton = app.buttons["localSdrfFilesButton"].firstMatch
        XCTAssertTrue(localFilesButton.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(localFilesButton)

        let newTemplateButton = app.buttons["newLocalSdrfFromTemplateButton"].firstMatch
        XCTAssertTrue(newTemplateButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(newTemplateButton)
        let createButton = app.buttons["confirmCreateTemplateSdrfButton"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(createButton)

        let attachButton = app.buttons["attachSdrfToJobButton"].firstMatch
        XCTAssertTrue(attachButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(attachButton)

        let jobRow = app.buttons["attachTargetJobRow_HEp-3 dormancy (PXD036453)"].firstMatch
        scrollDownUntilVisible(jobRow, in: app, maxSwipes: 4)
        XCTAssertTrue(jobRow.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-04-attach-sheet",
            caption: "Attach to Job lists your cached jobs and can create a new one. A warning icon marks jobs that already have a metadata table.",
            in: app
        )

        waitUntilHittableAndTap(jobRow)
        let replaceButton = app.buttons["confirmReplaceJobMetadataButton"].firstMatch
        XCTAssertTrue(replaceButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-05-replace-prompt",
            caption: "Cupcake always asks before replacing a job's existing metadata table.",
            in: app
        )

        waitUntilHittableAndTap(replaceButton)
        let waitingBadge = app.staticTexts["Waiting to attach to HEp-3 dormancy (PXD036453)"].firstMatch
        XCTAssertTrue(waitingBadge.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-06-waiting",
            caption: "Until the upload runs, the file shows Waiting to attach and keeps working as a normal editable copy.",
            in: app
        )

        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        waitUntilHittableAndTap(backButton)
        let closeButton = app.buttons["Close"].firstMatch
        XCTAssertTrue(closeButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(closeButton)

        let jobListRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobListRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobListRow)

        let pendingStatus = app.descendants(matching: .any).matching(identifier: "pendingLocalSdrfStatusLabel").firstMatch
        scrollDownUntilVisible(pendingStatus, in: app, maxSwipes: 8)
        XCTAssertTrue(pendingStatus.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "local-sdrf-07-pending-job",
            caption: "While the upload is queued, the job shows the local file as its pending table and opens it in the editor.",
            in: app
        )
    }

    @MainActor
    func testCaptureStaffColumnsManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        let templatesButton = app.buttons["manageMetadataTableTemplatesButton"].firstMatch
        if templatesButton.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(templatesButton)
        } else {
            tapOverflowItem("Table Templates", identifier: "manageMetadataTableTemplatesButton", in: app)
        }
        let templateRow = app.descendants(matching: .any).matching(identifier: "myTableTemplateRow_HEp-3 dormancy template").firstMatch
        XCTAssertTrue(templateRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(templateRow)
        let editButton = app.descendants(matching: .any).matching(identifier: "editTableTemplateButton").firstMatch
        XCTAssertTrue(editButton.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(editButton)

        let selectButton = app.buttons["templateColumnSelectModeButton"].firstMatch
        XCTAssertTrue(selectButton.waitForExistence(timeout: 15))
        XCTAssertTrue(app.textFields["templateColumnSearchField"].firstMatch.waitForExistence(timeout: 15))
        scrollDownUntilVisible(selectButton, in: app, maxSwipes: 6)
        Thread.sleep(forTimeInterval: 0.5)
        selectButton.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        let selectingMode = expectation(for: NSPredicate(format: "label == 'Done'"), evaluatedWith: selectButton)
        wait(for: [selectingMode], timeout: 5)

        let staffColumns = ["comment[instrument]", "comment[dissociation method]", "comment[collision energy]", "comment[precursor mass tolerance]", "comment[fragment mass tolerance]"]
        for name in staffColumns {
            let row = app.descendants(matching: .any).matching(identifier: "templateColumnRow_\(name)").firstMatch
            scrollDownInLowerHalf(untilVisible: row, in: app, maxSwipes: 30)
            XCTAssertTrue(row.isHittable, name)
            waitUntilHittableAndTap(row)
        }
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "staff-columns-01-template-select",
            caption: "In the template editor, Select turns on multi-select. Pick the columns core staff fill in, such as the instrument settings.",
            in: app
        )

        let staffOnlyButton = app.buttons["templateColumnBulkStaffOnlyButton"].firstMatch
        scrollUpUntilVisible(staffOnlyButton, in: app, maxSwipes: 30)
        XCTAssertTrue(staffOnlyButton.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(staffOnlyButton)
        Thread.sleep(forTimeInterval: 2.0)
        selectButton.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        let browsingMode = expectation(for: NSPredicate(format: "label == 'Select'"), evaluatedWith: selectButton)
        wait(for: [browsingMode], timeout: 5)
        let firstStaffRow = app.descendants(matching: .any).matching(identifier: "templateColumnRow_comment[instrument]").firstMatch
        scrollDownInLowerHalf(untilVisible: firstStaffRow, in: app, maxSwipes: 30)
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "staff-columns-02-template-marked",
            caption: "Staff Only marks the selected columns with an orange shield. Tables created from this template copy the setting.",
            in: app
        )

        let cancelEdit = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancelEdit.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(cancelEdit)
        let templatesBack = app.navigationBars["HEp-3 dormancy template"].buttons["BackButton"].firstMatch
        if templatesBack.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(templatesBack)
        }
        let templatesDone = app.buttons["tableTemplateManagementSheetDoneButton"].firstMatch
        XCTAssertTrue(templatesDone.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(templatesDone)

        captureStaffColumnsJob(asStaff: true, app: app)

        app.terminate()
        app.launch()
        signIn(app, username: "submitter", password: "submitter123")
        waitForSignInSyncToFinish(in: app)
        captureStaffColumnsJob(asStaff: false, app: app)
    }

    @MainActor
    private func captureStaffColumnsJob(asStaff: Bool, app: XCUIApplication) {
        openTab("Jobs", in: app)
        if asStaff {
            let modePicker = app.segmentedControls["jobModeFilterPicker"].firstMatch
            XCTAssertTrue(modePicker.waitForExistence(timeout: 10))
            waitUntilHittableAndTap(modePicker.buttons["Assigned"])
        }
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 follow-up").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 20))
        waitUntilHittableAndTap(jobRow)
        let openEditorButton = app.buttons["openMetadataEditorButton"].firstMatch
        XCTAssertTrue(waitForTextAppearing("Lab Group", in: app, timeout: 15))
        scrollDownUntilVisible(openEditorButton, in: app, maxSwipes: 8)
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 8))
        if !asStaff {
            Thread.sleep(forTimeInterval: 0.4)
            captureScreenshot(
                lineup: "steps-ios",
                name: "staff-columns-03-summary",
                caption: "The submitter's job summary counts the staff-only columns that came from the template.",
                in: app
            )
        }
        waitUntilHittableAndTap(openEditorButton)
        let staffFilter = app.segmentedControls["staffOnlyFilterPicker"].firstMatch
        XCTAssertTrue(staffFilter.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(staffFilter.buttons["Staff"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "metadataTableListRow_comment[instrument]").firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: asStaff ? "staff-columns-05-staff-view" : "staff-columns-04-submitter-view",
            caption: asStaff
                ? "Assigned core staff can fill in the staff-only columns. The Show picker switches between all, user, and staff columns."
                : "The submitter sees the staff-only columns but cannot edit them. Every other column stays editable.",
            in: app
        )
        if asStaff {
            captureImportScopeAndExportMenus(app: app)
        }
    }

    @MainActor
    private func captureImportScopeAndExportMenus(app: XCUIApplication) {
        let importMenu = app.descendants(matching: .any).matching(identifier: "importMenu").firstMatch
        XCTAssertTrue(importMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(importMenu)
        XCTAssertTrue(app.buttons["Staff Columns Only"].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "staff-columns-06-import-scope",
            caption: "Core staff choose under Columns to Import whether an import fills all columns or only the submitter columns.",
            in: app
        )
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        Thread.sleep(forTimeInterval: 0.6)

        let exportMenu = app.descendants(matching: .any).matching(identifier: "exportMenu").firstMatch
        XCTAssertTrue(exportMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(exportMenu)
        let annotationToggle = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "includeAnnotationToolToggle", "Name Cupcake in the SDRF")).firstMatch
        XCTAssertTrue(annotationToggle.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(annotationToggle)
        Thread.sleep(forTimeInterval: 0.6)
        if !annotationToggle.exists {
            waitUntilHittableAndTap(exportMenu)
            XCTAssertTrue(annotationToggle.waitForExistence(timeout: 5))
        }
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "job-08-export-menu",
            caption: "Exporting the metadata table as an Excel spreadsheet or SDRF file, with the app named in the SDRF file.",
            in: app
        )
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        Thread.sleep(forTimeInterval: 0.4)
    }

    @MainActor
    func testCaptureMetadataEditorIOSManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)

        let openEditorButton = app.buttons["openMetadataEditorButton"].firstMatch
        XCTAssertTrue(waitForTextAppearing("Lab Group", in: app, timeout: 15))
        scrollDownUntilVisible(openEditorButton, in: app, maxSwipes: 8)
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "metadata-editor-01-summary",
            caption: "The job screen shows a metadata summary card with table name, sample count, column count, required empty cells, staff-only columns, and Open Editor.",
            in: app
        )

        waitUntilHittableAndTap(openEditorButton)
        let phoneModePicker = app.segmentedControls["metadataPhoneViewModePicker"].firstMatch
        XCTAssertTrue(phoneModePicker.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "metadataTableListRow_source name").firstMatch.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "metadata-editor-02-groups",
            caption: "On iPhone, Groups lists each column by its shared values and collapses unique-per-sample columns into a single expandable row.",
            in: app
        )

        let sampleButton = phoneModePicker.buttons["Sample"]
        XCTAssertTrue(sampleButton.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(sampleButton)
        XCTAssertTrue(app.buttons["sampleCardRow_source name_1"].firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "metadata-editor-03-sample-card",
            caption: "Sample view shows every column for one sample at a time, with previous and next controls for checking samples at the instrument.",
            in: app
        )

        let mapButton = phoneModePicker.buttons["Map"]
        XCTAssertTrue(mapButton.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(mapButton)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "overviewMapColumn_source name").firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "metadata-editor-04-overview-map",
            caption: "Map view shows one square per cell coloured and marked by state, with zoom steps and tap-to-jump into any column.",
            in: app
        )

        let groupsButton = phoneModePicker.buttons["Groups"]
        waitUntilHittableAndTap(groupsButton)
        Thread.sleep(forTimeInterval: 0.4)

        let columnFilter = app.textFields["metadataTableColumnFilterField"].firstMatch
        XCTAssertTrue(columnFilter.waitForExistence(timeout: 8))
        replaceText(in: columnFilter, with: "replicate", in: app)
        dismissKeyboardIfPresent(in: app)
        Thread.sleep(forTimeInterval: 0.4)

        let pasteButton = app.buttons["pasteTSVButton"].firstMatch
        XCTAssertTrue(pasteButton.waitForExistence(timeout: 8))
        let findButton = app.buttons["tableFindReplaceButton"].firstMatch
        if findButton.exists {
            findButton.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
        }
        pasteButton.tap()
        let pasteField = firstExisting(app.textViews["tsvPasteInputField"], app.textFields["tsvPasteInputField"])
        XCTAssertTrue(pasteField.waitForExistence(timeout: 8))
        replaceText(in: pasteField, with: "1\n2\nthree", in: app)
        let keyboardDone = app.buttons["tsvPasteKeyboardDoneButton"].firstMatch
        if keyboardDone.waitForExistence(timeout: 3) {
            keyboardDone.tap()
        }
        let keyboardGone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.keyboards.element)
        wait(for: [keyboardGone], timeout: 5)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "metadata-editor-05-paste-preview",
            caption: "Paste TSV previews every parsed cell change and flags invalid or locked cells before applying.",
            in: app
        )
        waitUntilHittableAndTap(app.navigationBars.buttons["Cancel"].firstMatch)
        Thread.sleep(forTimeInterval: 0.4)
        replaceText(in: columnFilter, with: "", in: app)
        dismissKeyboardIfPresent(in: app)
        Thread.sleep(forTimeInterval: 0.4)

        let findReplaceButton = app.buttons["tableFindReplaceButton"].firstMatch
        XCTAssertTrue(findReplaceButton.waitForExistence(timeout: 8))
        if !findReplaceButton.isHittable {
            pasteButton.swipeRight()
            Thread.sleep(forTimeInterval: 0.4)
        }
        findReplaceButton.tap()
        let findField = app.textFields["tableFindTextField"].firstMatch
        XCTAssertTrue(findField.waitForExistence(timeout: 8))
        findField.tap()
        findField.typeText("homo sapiens")
        let replaceField = app.textFields["tableReplaceTextField"].firstMatch
        replaceField.tap()
        replaceField.typeText("Homo sapiens")
        dismissKeyboardIfPresent(in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "metadata-editor-06-find-replace",
            caption: "Find & Replace previews every matching cell across the current column or whole table before replacing.",
            in: app
        )
        waitUntilHittableAndTap(app.navigationBars.buttons["Cancel"].firstMatch)
    }

    @MainActor
    func testCaptureMetadataEditorIPadManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)

        let openEditorButton = app.buttons["openMetadataEditorButton"].firstMatch
        scrollDownUntilVisible(openEditorButton, in: app, maxSwipes: 8)
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 10))
        if openEditorButton.frame.maxY > app.windows.firstMatch.frame.maxY - 160 {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)))
            Thread.sleep(forTimeInterval: 0.5)
        }
        waitUntilHittableAndTap(openEditorButton)

        let sampleHeader = app.staticTexts["metadataGridSampleColumnHeader"].firstMatch
        let layoutPicker = app.segmentedControls["metadataTableViewModePicker"].firstMatch
        XCTAssertTrue(layoutPicker.waitForExistence(timeout: 15))
        if !sampleHeader.exists {
            let gridBtn = layoutPicker.buttons["Grid"]
            if gridBtn.waitForExistence(timeout: 5) {
                waitUntilHittableAndTap(gridBtn)
            }
        }
        XCTAssertTrue(sampleHeader.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "gui-ipados",
            name: "metadata-editor-grid",
            caption: "On iPad, the full-screen metadata editor opens in Grid layout with a frozen sample column, pinned column headers, spreadsheet tools, and an Open in New Window option.",
            in: app
        )

        let groupedBtn = layoutPicker.buttons["Grouped"]
        XCTAssertTrue(groupedBtn.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(groupedBtn)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "metadataTableListRow_source name").firstMatch.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "gui-ipados",
            name: "metadata-editor-grouped",
            caption: "Switch the toolbar picker to Grouped to review and edit shared values per column.",
            in: app
        )
    }

    @MainActor
    func testCaptureIPadBenchModeManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let openBenchButton = app.buttons["openBenchModeButton"]
        XCTAssertTrue(openBenchButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(openBenchButton)
        XCTAssertTrue(app.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        moveBenchToTimedStep(in: app)
        Thread.sleep(forTimeInterval: 0.8)
        captureScreenshot(
            lineup: "gui-ipados",
            name: "bench-mode-ipad",
            caption: "On iPadOS, Bench Mode uses two columns: step instructions, the checklist and the timer on the left, and the current step and active hotkeys on the right.",
            in: app
        )
    }

    @MainActor
    func testCaptureTableToolsManualSteps() throws {
        let fixture = ManualAdminToolsFixture(baseURL: baseURL)
        let tableID = try blocking { try await fixture.seedTable() }
        addTeardownBlock { try? await fixture.removeTables() }

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launchEnvironment["CUPCAKE_UI_TEST_PICK_FILE"] = ManualAdminToolsFixture.fixturePath("hep3-instrument-columns.tsv")
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        tapToolbarOrOverflow("metadataTablesBrowserButton", label: "Metadata Tables", in: app)
        let search = app.textFields["metadataTablesBrowserSearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("SDRF tools\n")
        let row = app.descendants(matching: .any).matching(identifier: "metadataTableRow_\(ManualAdminToolsFixture.tableName)").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(row)

        openTableTool("validateSDRFButton", label: "Validate SDRF…", in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "validationSchema_ms-proteomics").firstMatch.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "table-tools-01-validate-setup", caption: "Validate SDRF: choose the schemas to check against and the checks to run.", in: app)
        waitUntilHittableAndTap(app.buttons["runValidationButton"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "validationSummary").firstMatch.waitForExistence(timeout: 120))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "table-tools-02-validate-report", caption: "The report lists each problem with its row, column and a suggested fix.", in: app)
        waitUntilHittableAndTap(app.buttons["closeValidationButton"])

        openTableTool("columnOverrideButton", label: "Override Columns from File…", in: app)
        waitUntilHittableAndTap(app.buttons["chooseOverrideFileButton"])
        let previewButton = app.buttons["previewColumnOverrideButton"]
        XCTAssertTrue(previewButton.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "table-tools-03-override-mapping", caption: "Each file column maps to a table column, a new column, or is ignored.", in: app)
        waitUntilHittableAndTap(previewButton)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "columnOverrideAdd_comment[instrument]").firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "table-tools-04-override-preview", caption: "The preview shows which columns change and which are added before anything is saved.", in: app)
        waitUntilHittableAndTap(app.buttons["commitColumnOverrideButton"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "columnOverrideResult").firstMatch.waitForExistence(timeout: 60))
        waitUntilHittableAndTap(app.buttons["doneColumnOverrideButton"])
        let afterOverride = try blocking { try await fixture.columnNames(tableID: tableID) }
        XCTAssertTrue(afterOverride.contains("comment[instrument]"), "\(afterOverride)")

        openTableTool("reorderBySchemaButton", label: "Reorder by Schema…", in: app)
        let confirmReorder = app.buttons["confirmReorderBySchemaButton"]
        XCTAssertTrue(confirmReorder.waitForExistence(timeout: 15))
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, !confirmReorder.isEnabled { Thread.sleep(forTimeInterval: 0.2) }
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "table-tools-05-reorder", caption: "Reorder by Schema puts the columns in the order the chosen schemas define.", in: app)
        waitUntilHittableAndTap(confirmReorder)
        var reordered: [String] = []
        for _ in 0..<60 {
            reordered = try blocking { try await fixture.columnNames(tableID: tableID) }
            if reordered.first == "source name" { break }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(reordered.first, "source name")
    }

    @MainActor
    func testCaptureSystemNotificationsManualSteps() throws {
        let fixture = ManualAdminToolsFixture(baseURL: baseURL)
        try blocking { try await fixture.seedSystemNotifications() }
        addTeardownBlock { try? await fixture.removeSeededNotifications() }

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        let bell = app.buttons["notificationsButton"]
        XCTAssertTrue(bell.waitForExistence(timeout: 15))
        dismissSavePasswordPrompt(waitingUpTo: 3)
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: bell)
        waitForExpectations(timeout: 5)
        waitUntilHittableAndTap(bell)
        let lowStockRow = app.descendants(matching: .any).matching(identifier: "notificationRow_\(ManualAdminToolsFixture.lowStockTitle)").firstMatch
        XCTAssertTrue(lowStockRow.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "notificationRow_\(ManualAdminToolsFixture.maintenanceDueTitle)").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notificationRow_\(ManualAdminToolsFixture.personMessageTitle)").firstMatch.exists)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios", name: "notifications-01-inbox",
            caption: "Notifications shows maintenance, booking and reagent alerts from the server. Unread ones are marked with a dot.", in: app
        )

        waitUntilHittableAndTap(lowStockRow)
        XCTAssertTrue(lowStockRow.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["recordActionButton"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "notifications-02-opened", caption: "Tapping a reagent alert opens that reagent.", in: app)

        popBackToTabs(in: app)
        waitUntilHittableAndTap(bell)
        let markAll = app.buttons["markAllNotificationsReadButton"]
        XCTAssertTrue(markAll.waitForExistence(timeout: 10))
        XCTAssertTrue(lowStockRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(markAll)
        expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: markAll)
        waitForExpectations(timeout: 15)

        let states = try blocking { try await fixture.notificationReadStates() }
        XCTAssertEqual(states[ManualAdminToolsFixture.lowStockTitle], true)
        XCTAssertEqual(states[ManualAdminToolsFixture.maintenanceDueTitle], true)
        XCTAssertEqual(states[ManualAdminToolsFixture.personMessageTitle], false)
    }

    @MainActor
    func testCaptureJobDetailsManualSteps() throws {
        let fixture = ManualAdminToolsFixture(baseURL: baseURL)
        try blocking { try await fixture.restoreJobDetails() }
        try blocking { try await fixture.seedSearchEngineHistory() }
        addTeardownBlock { try? await fixture.restoreJobDetails() }

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_\(ManualAdminToolsFixture.editedJobName)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)
        let editButton = app.buttons["editJobDetailsButton"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(editButton)

        let sampleField = app.textFields["jobDetailsSampleNumberField"]
        XCTAssertTrue(sampleField.waitForExistence(timeout: 15))
        replaceText(in: sampleField, with: "13", in: app)
        let methodField = app.textFields["jobDetailsMethodField"]
        waitUntilHittableAndTap(methodField)
        methodField.typeText("DDA")
        let locationField = app.textFields["jobDetailsLocationField"]
        waitUntilHittableAndTap(locationField)
        locationField.typeText("Orbitrap Velos bench\n")
        dismissKeyboardIfPresent(in: app)
        XCTAssertTrue(app.keyboards.element.waitForNonExistence(timeout: 5))

        let engineMenu = app.buttons["jobDetailsSearchEngineSuggestions"]
        XCTAssertTrue(engineMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(engineMenu)
        let engineItem = firstExisting(app.collectionViews.buttons["MaxQuant"], app.buttons["MaxQuant"])
        XCTAssertTrue(engineItem.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "job-details-01-suggestions", caption: "Search engines and versions you used on earlier jobs are offered as suggestions.", in: app)
        waitUntilHittableAndTap(engineItem)
        let versionMenu = app.buttons["jobDetailsSearchEngineVersionSuggestions"]
        XCTAssertTrue(versionMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(versionMenu)
        let versionItem = firstExisting(app.collectionViews.buttons["2.4.2"], app.buttons["2.4.2"])
        XCTAssertTrue(versionItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(versionItem)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "job-details-02-filled", caption: "Job Details: name, number of samples, search engine and version, method and location.", in: app)
        let save = app.buttons["confirmJobDetailsButton"]
        XCTAssertTrue(save.isEnabled)
        waitUntilHittableAndTap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))

        let job = try blocking { try await fixture.jobDetails(id: ManualAdminToolsFixture.editedJobID) }
        XCTAssertEqual(job["sample_number"] as? Int, 13)
        XCTAssertEqual(job["search_engine"] as? String, "MaxQuant")
        XCTAssertEqual(job["search_engine_version"] as? String, "2.4.2")
        XCTAssertEqual(job["method"] as? String, "DDA")
        XCTAssertEqual(job["location"] as? String, "Orbitrap Velos bench")
        XCTAssertEqual(job["job_name"] as? String, ManualAdminToolsFixture.editedJobName)
    }

    @MainActor
    func testCaptureInstrumentFilesAndTemplateTableManualSteps() throws {
        let fixture = ManualAdminToolsFixture(baseURL: baseURL)
        try blocking { try await fixture.removeInstrumentFiles() }
        try blocking { try await fixture.removeTemplateTables() }
        addTeardownBlock {
            try? await fixture.removeInstrumentFiles()
            try? await fixture.removeTemplateTables()
        }

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launchEnvironment["CUPCAKE_UI_TEST_PICK_FILE"] = ManualAdminToolsFixture.fixturePath(ManualAdminToolsFixture.instrumentFileName)
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Inventory", in: app)
        let picker = firstExisting(app.segmentedControls["inventorySectionPicker"], app.otherElements["inventorySectionPicker"])
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(picker.buttons["Instruments"])
        XCTAssertTrue(waitForTextAppearing("LTQ Orbitrap Velos", in: app, timeout: 10))
        waitUntilHittableAndTap(firstExisting(app.buttons["LTQ Orbitrap Velos"], findStaticText(containing: "LTQ Orbitrap Velos", in: app)))
        XCTAssertTrue(app.buttons["bookInstrumentButton"].waitForExistence(timeout: 10))

        let moreMenu = firstExisting(app.buttons["instrumentMoreMenu"], app.navigationBars.buttons["More"])
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)
        let filesItem = firstExisting(app.buttons["instrumentFilesButton"], app.buttons["Files…"])
        XCTAssertTrue(filesItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(filesItem)
        let descriptionField = app.textFields["instrumentFileDescriptionField"]
        XCTAssertTrue(descriptionField.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(descriptionField)
        descriptionField.typeText("Operating guide for the LTQ Orbitrap Velos")
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["uploadInstrumentFileButton"])
        var files: [[String: Any]] = []
        for _ in 0..<30 {
            files = try blocking { try await fixture.instrumentFiles() }
            if !files.isEmpty { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let uploaded = try XCTUnwrap(files.first)
        XCTAssertEqual(uploaded["folder_name"] as? String, "Manuals")
        let fileID = try XCTUnwrap(uploaded["id"] as? Int)
        XCTAssertTrue(app.buttons["openInstrumentFile_\(fileID)"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "instrument-files-01", caption: "Instrument Files keeps manuals, certificates and maintenance documents for the instrument.", in: app)
        waitUntilHittableAndTap(app.buttons["closeInstrumentFilesButton"])

        popBackToTabs(in: app)
        openTab("Jobs", in: app)
        tapToolbarOrOverflow("metadataTablesBrowserButton", label: "Metadata Tables", in: app)
        XCTAssertTrue(app.textFields["metadataTablesBrowserSearchField"].waitForExistence(timeout: 10))
        tapToolbarOrOverflow("newTableFromTemplateButton", label: "New Table from Template…", in: app)
        let templatePicker = firstExisting(app.buttons["createTableTemplatePicker"], app.otherElements["createTableTemplatePicker"])
        XCTAssertTrue(templatePicker.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(templatePicker)
        let templateItem = firstExisting(app.collectionViews.buttons[ManualAdminToolsFixture.tableTemplateName], app.buttons[ManualAdminToolsFixture.tableTemplateName])
        XCTAssertTrue(templateItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(templateItem)
        replaceText(in: app.textFields["createTableSampleCountField"], with: "6", in: app)
        let nameField = app.textFields["createTableNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(nameField)
        nameField.typeText(ManualAdminToolsFixture.templateTableName + "\n")
        dismissKeyboardIfPresent(in: app)
        XCTAssertTrue(app.keyboards.element.waitForNonExistence(timeout: 5))
        let labGroupPicker = firstExisting(app.buttons["createTableLabGroupPicker"], app.otherElements["createTableLabGroupPicker"])
        XCTAssertTrue(labGroupPicker.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(labGroupPicker)
        let groupItem = firstExisting(app.collectionViews.buttons[ManualAdminToolsFixture.labGroupName], app.buttons[ManualAdminToolsFixture.labGroupName])
        XCTAssertTrue(groupItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(groupItem)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "table-from-template-01", caption: "New Table from Template: pick a template, then name the table and set its samples and lab group.", in: app)
        waitUntilHittableAndTap(app.buttons["confirmCreateTableButton"])
        var created: [[String: Any]] = []
        for _ in 0..<30 {
            created = try blocking { try await fixture.templateTables() }
            if !created.isEmpty { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let table = try XCTUnwrap(created.first)
        XCTAssertEqual(table["sample_count"] as? Int, 6)
        XCTAssertEqual(table["lab_group"] as? Int, ManualAdminToolsFixture.labGroupID)
        XCTAssertTrue(app.buttons["confirmCreateTableButton"].waitForNonExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        captureScreenshot(lineup: "steps-ios", name: "table-from-template-02", caption: "The new table opens with the template's columns, ready to fill in.", in: app)
    }

    @MainActor
    func testCaptureInstrumentManagementManualSteps() throws {
        let fixture = ManualAdminToolsFixture(baseURL: baseURL)
        try blocking { try await fixture.cleanUpInstrumentAndInvitations() }
        try blocking { try await fixture.invite() }
        addTeardownBlock { try? await fixture.cleanUpInstrumentAndInvitations() }

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launchEnvironment["CUPCAKE_UI_TEST_PICK_FILE"] = ManualAdminToolsFixture.fixturePath("orbitrap-calibration-report.txt")
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Inventory", in: app)
        let picker = firstExisting(app.segmentedControls["inventorySectionPicker"], app.otherElements["inventorySectionPicker"])
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(picker.buttons["Instruments"])
        XCTAssertTrue(waitForTextAppearing("LTQ Orbitrap Velos", in: app, timeout: 10))
        waitUntilHittableAndTap(firstExisting(app.buttons["LTQ Orbitrap Velos"], findStaticText(containing: "LTQ Orbitrap Velos", in: app)))
        XCTAssertTrue(app.buttons["bookInstrumentButton"].waitForExistence(timeout: 10))

        let addSupport = app.buttons["addSupportInformationButton"]
        scrollDownInLowerHalf(untilVisible: addSupport, in: app, maxSwipes: 20)
        XCTAssertTrue(addSupport.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(addSupport)
        for (field, text) in [
            ("supportVendorField", ManualAdminToolsFixture.vendorName),
            ("supportManufacturerField", "Thermo Fisher Scientific"),
            ("supportSerialField", "LTQ-VEL-0451"),
            ("supportFrequencyField", "90"),
            ("supportWarrantyStartField", "2025-01-15"),
            ("supportWarrantyEndField", "2027-01-14"),
        ] {
            let element = app.textFields[field]
            XCTAssertTrue(element.waitForExistence(timeout: 5), field)
            if !element.isHittable { dismissKeyboardIfPresent(in: app) }
            waitUntilHittableAndTap(element)
            element.typeText(text)
        }
        waitUntilHittableAndTap(app.buttons["saveSupportInformationButton"])
        var support: [String: Any]?
        for _ in 0..<20 {
            support = try blocking { try await fixture.support() }
            if support != nil { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let supportID = try XCTUnwrap(support?["id"] as? Int)

        let addContact = app.buttons["addVendorContact_\(supportID)"]
        scrollDownInLowerHalf(untilVisible: addContact, in: app, maxSwipes: 20)
        XCTAssertTrue(addContact.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(addContact)
        for (field, text) in [("contactNameField", "Field service desk"), ("contactEmailField", "service@example.org"), ("contactPhoneField", "+1 555 0100")] {
            let element = app.textFields[field]
            XCTAssertTrue(element.waitForExistence(timeout: 5), field)
            if !element.isHittable { dismissKeyboardIfPresent(in: app) }
            waitUntilHittableAndTap(element)
            element.typeText(text)
        }
        waitUntilHittableAndTap(app.buttons["saveContactButton"])
        var contacts: [[String: Any]] = []
        for _ in 0..<20 {
            contacts = try blocking { try await fixture.support()?["vendor_contacts"] as? [[String: Any]] ?? [] }
            if !contacts.isEmpty { break }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(contacts.first?["contact_name"] as? String, "Field service desk")
        let contactRow = app.descendants(matching: .any).matching(identifier: "supportContact_Field service desk").firstMatch
        XCTAssertTrue(contactRow.waitForExistence(timeout: 15))
        scrollDownInLowerHalf(untilVisible: addContact, in: app, maxSwipes: 6)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "instrument-support-01", caption: "Support lists the vendor, manufacturer, serial number, service interval, warranty and contacts.", in: app)

        let files = app.buttons["maintenanceLogFiles_\(ManualAdminToolsFixture.maintenanceLogID)"]
        scrollUpInLowerHalf(untilVisible: files, in: app)
        XCTAssertTrue(files.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(files)
        let noteField = firstExisting(app.textFields["maintenanceNoteField"], app.textViews["maintenanceNoteField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(noteField)
        noteField.typeText("Replaced the spray emitter before calibrating.")
        waitUntilHittableAndTap(app.buttons["addMaintenanceNoteButton"])
        waitUntilHittableAndTap(app.buttons["attachMaintenanceFileButton"])
        var uploaded: [[String: Any]] = []
        for _ in 0..<30 {
            uploaded = try blocking { try await fixture.attachments() }
            if uploaded.count == 2 { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let file = try XCTUnwrap(uploaded.first { $0["annotation_type"] as? String == "file" })
        let fileID = try XCTUnwrap(file["id"] as? Int)
        XCTAssertTrue(app.buttons["openMaintenanceAttachment_\(fileID)"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "instrument-maintenance-files-01", caption: "Notes & Files on a maintenance log: written notes and attached reports.", in: app)
        waitUntilHittableAndTap(app.buttons["closeMaintenanceAttachmentsButton"])

        let moreMenu = firstExisting(app.buttons["instrumentMoreMenu"], app.navigationBars.buttons["More"])
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)
        let accessItem = firstExisting(app.buttons["instrumentAccessButton"], app.buttons["Manage Access…"])
        XCTAssertTrue(accessItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(accessItem)
        let userSearch = app.textFields["instrumentAccessUserSearch"]
        XCTAssertTrue(userSearch.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(userSearch)
        userSearch.typeText("submitter")
        let grant = app.buttons["grantInstrumentAccess_submitter"]
        XCTAssertTrue(grant.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(grant)
        dismissKeyboardIfPresent(in: app)
        let manageToggle = app.switches["permissionManage_submitter"]
        XCTAssertTrue(manageToggle.waitForExistence(timeout: 15))
        manageToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        var granted: [String: Any]?
        for _ in 0..<20 {
            granted = try blocking { try await fixture.permission(username: "submitter") }
            if granted?["can_manage"] as? Bool == true { break }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(granted?["can_manage"] as? Bool, true)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "instrument-access-01", caption: "Instrument Access: who can view, book and manage this instrument.", in: app)
        waitUntilHittableAndTap(app.buttons["revokeInstrumentAccess_submitter"])
        for _ in 0..<20 {
            if try blocking({ try await fixture.permission(username: "submitter") }) == nil { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let removed = try blocking { try await fixture.permission(username: "submitter") }
        XCTAssertNil(removed)
        waitUntilHittableAndTap(app.buttons["closeInstrumentAccessButton"])

        popBackToTabs(in: app)
        openTab("Jobs", in: app)
        tapToolbarOrOverflow("labGroupsButton", label: "Lab Groups", in: app)
        let groupRow = app.descendants(matching: .any).matching(identifier: "labGroupRow_\(ManualAdminToolsFixture.labGroupName)").firstMatch
        XCTAssertTrue(groupRow.waitForExistence(timeout: 20))
        waitUntilHittableAndTap(groupRow)
        let cancelInvite = app.buttons["cancelInvitation_\(ManualAdminToolsFixture.invitedEmail)"]
        XCTAssertTrue(cancelInvite.waitForExistence(timeout: 15))
        scrollDownUntilVisible(cancelInvite, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "lab-group-invitations-01", caption: "Pending Invitations lists the invitations nobody has answered yet.", in: app)
        waitUntilHittableAndTap(cancelInvite)
        let confirm = firstExisting(app.buttons["confirmCancelInvitationButton"].firstMatch, app.sheets.buttons["Cancel Invitation"].firstMatch, app.alerts.buttons["Cancel Invitation"].firstMatch)
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        var statuses: [String] = []
        for _ in 0..<20 {
            statuses = try blocking { try await fixture.invitationStatuses() }
            if !statuses.isEmpty && statuses.allSatisfy({ $0 == "cancelled" }) { break }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(!statuses.isEmpty && statuses.allSatisfy { $0 == "cancelled" }, "\(statuses)")
    }

    @MainActor
    private func tapToolbarOrOverflow(_ identifier: String, label: String, in app: XCUIApplication) {
        let direct = app.buttons[identifier]
        if direct.waitForExistence(timeout: 3), direct.isHittable {
            waitUntilHittableAndTap(direct)
            return
        }
        let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.buttons["More"].exists }
        let more = bars.last?.buttons["More"] ?? app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "No \(identifier) and no toolbar overflow")
        waitUntilHittableAndTap(more)
        let item = firstExisting(app.buttons[identifier], app.buttons[label], app.collectionViews.buttons[label])
        XCTAssertTrue(item.waitForExistence(timeout: 5), label)
        waitUntilHittableAndTap(item)
    }

    @MainActor
    private func openTableTool(_ identifier: String, label: String, in app: XCUIApplication) {
        tapToolbarOrOverflow("tableToolsMenu", label: "Table Tools", in: app)
        let item = firstExisting(app.buttons[identifier], app.buttons[label], app.collectionViews.buttons[label])
        XCTAssertTrue(item.waitForExistence(timeout: 5), identifier)
        waitUntilHittableAndTap(item)
    }

    private func blocking<T>(_ operation: @escaping @Sendable () async throws -> T) throws -> T {
        nonisolated(unsafe) var outcome: Result<T, Error>?
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            do { outcome = .success(try await operation()) } catch { outcome = .failure(error) }
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + 60) == .success, let outcome else {
            throw NSError(domain: "ManualAdminTools", code: -1, userInfo: [NSLocalizedDescriptionKey: "Fixture call timed out"])
        }
        return try outcome.get()
    }

    @MainActor
    private func captureProtocols(in app: XCUIApplication) {
        openTab("Protocols", in: app)

        waitUntilHittableAndTap(app.buttons["newProtocolButton"])
        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "protocol-01-create", caption: "New Protocol prompts for a title, optional description, and visibility.", in: app)

        titleField.tap()
        titleField.typeText("Rab10 starter culture")
        let descriptionField = firstExisting(app.textViews["newProtocolDescriptionField"], app.textFields["newProtocolDescriptionField"])
        if descriptionField.waitForExistence(timeout: 3) {
            descriptionField.tap()
            descriptionField.typeText("Starter culture for Rab10 (1-181) expression.")
        }
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "protocol-02-filled", caption: "Filling in the title and description for the protocol.", in: app)

        waitUntilHittableAndTap(app.buttons["createProtocolButton"])
        XCTAssertTrue(waitForTextAppearing("Rab10 starter culture", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-ios", name: "protocols-list", caption: "Protocols: your lab's reusable, versioned procedures.", in: app)

        let protocolRow = findStaticText(containing: "Rab10 starter culture", in: app)
        scrollDownUntilVisible(protocolRow, in: app)
        waitUntilHittableAndTap(protocolRow)
        XCTAssertTrue(app.buttons["addSectionButton"].waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "protocol-03-detail", caption: "The new protocol opens on its detail screen, ready for sections.", in: app)

        waitUntilHittableAndTap(app.buttons["addSectionButton"])
        let renameSectionButton = app.buttons["renameSectionButton"]
        XCTAssertTrue(renameSectionButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(renameSectionButton)
        let sectionField = firstExisting(app.textFields["addTextSheetField"], app.textViews["addTextSheetField"])
        XCTAssertTrue(sectionField.waitForExistence(timeout: 10))
        replaceText(in: sectionField, with: "Overnight culture", in: app)
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "protocol-04-add-section", caption: "Naming a section to group related steps.", in: app)

        waitUntilHittableAndTap(app.buttons["addTextSheetSaveButton"])
        XCTAssertTrue(waitForTextAppearing("Overnight culture", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "protocol-05-section-added", caption: "The section screen ready for adding steps.", in: app)

        let addStepButton = app.buttons["addStepButton"]
        waitUntilHittableAndTap(addStepButton)
        let stepDescField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"])
        XCTAssertTrue(stepDescField.waitForExistence(timeout: 10))
        stepDescField.tap()
        stepDescField.typeText("Transfer the selected colony into 300 mL LB Broth Medium.")
        let durationField = app.textFields["stepDurationField"]
        scrollDownUntilVisible(durationField, in: app)
        durationField.tap()
        durationField.typeText("20")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "protocol-06-add-step", caption: "Entering the step instructions and an optional duration in days, hours, minutes and seconds.", in: app)

        waitUntilHittableAndTap(app.buttons["addStepSaveButton"])
        XCTAssertTrue(waitForTextAppearing("Transfer the selected colony", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "protocol-07-step-added", caption: "The saved step appears inside the section with its 20 minute duration.", in: app)

        captureReagentTemplateTokens(in: app)

        let sectionBack = app.navigationBars.buttons.element(boundBy: 0)
        if sectionBack.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(sectionBack)
            Thread.sleep(forTimeInterval: 0.5)
        }

        let rateButton = app.buttons["rateProtocolButton"]
        if rateButton.waitForExistence(timeout: 3), rateButton.isHittable {
            waitUntilHittableAndTap(rateButton)
        } else {
            tapOverflowItem("Rate Protocol", identifier: "rateProtocolButton", in: app)
        }
        if app.buttons["saveRatingButton"].waitForExistence(timeout: 8) {
            let complexitySlider = app.sliders["complexityRatingSlider"]
            if complexitySlider.exists { complexitySlider.adjust(toNormalizedSliderPosition: 0.4) }
            let durationSlider = app.sliders["durationRatingSlider"]
            if durationSlider.exists { durationSlider.adjust(toNormalizedSliderPosition: 0.6) }
            captureScreenshot(lineup: "steps-ios", name: "protocol-08-rate", caption: "Rating a protocol's complexity and duration accuracy on a 0 to 10 scale.", in: app)
            waitUntilHittableAndTap(app.buttons["saveRatingButton"])
            Thread.sleep(forTimeInterval: 0.5)
        }

        let manageAccessButton = app.buttons["manageProtocolAccessButton"]
        if manageAccessButton.waitForExistence(timeout: 3), manageAccessButton.isHittable {
            waitUntilHittableAndTap(manageAccessButton)
        } else {
            tapOverflowItem("Manage Access", identifier: "manageProtocolAccessButton", in: app)
        }
        if waitForTextAppearing("Manage Access", in: app, timeout: 8) {
            captureScreenshot(lineup: "steps-ios", name: "protocol-09-access", caption: "Managing protocol editors and viewers.", in: app)
            dismissTopSheet(in: app)
        }

        popBackToTabs(in: app)
    }

    @MainActor
    private func captureReagentTemplateTokens(in app: XCUIApplication) {
        let stepRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "stepRow_")).firstMatch
        XCTAssertTrue(stepRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(stepRow)

        let attachReagentButton = app.buttons["attachReagentButton"]
        XCTAssertTrue(attachReagentButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(attachReagentButton)

        let reagentNameField = app.textFields["reagentNameField"]
        XCTAssertTrue(reagentNameField.waitForExistence(timeout: 10))
        reagentNameField.tap()
        reagentNameField.typeText("LB Broth Medium")
        let suggestionButton = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "reagentSuggestionButton", "LB Broth Medium (mL)")).firstMatch
        if suggestionButton.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(suggestionButton)
        } else {
            dismissKeyboardIfPresent(in: app)
            let unitPicker = firstExisting(app.buttons["reagentUnitPicker"], app.otherElements["reagentUnitPicker"])
            if unitPicker.waitForExistence(timeout: 3) {
                waitUntilHittableAndTap(unitPicker)
                let millilitreOption = app.buttons["mL"]
                if millilitreOption.waitForExistence(timeout: 3) {
                    waitUntilHittableAndTap(millilitreOption)
                }
            }
        }

        let quantityField = app.textFields["reagentQuantityField"]
        XCTAssertTrue(quantityField.waitForExistence(timeout: 5))
        quantityField.tap()
        quantityField.typeText("300")
        dismissKeyboardIfPresent(in: app)

        waitUntilHittableAndTap(app.buttons["saveReagentButton"])
        Thread.sleep(forTimeInterval: 0.8)

        let editStepButton = app.buttons["editStepButton"]
        XCTAssertTrue(editStepButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(editStepButton)

        let stepDescField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"])
        XCTAssertTrue(stepDescField.waitForExistence(timeout: 10))
        replaceText(in: stepDescField, with: "Transfer the selected colony into ", in: app)
        captureScreenshot(lineup: "steps-ios", name: "protocol-13-insert-reagent-button", caption: "The Insert Reagent button opens a picker of attached reagents and their properties.", in: app)

        waitUntilHittableAndTap(app.buttons["insertReagentTokenButton"])
        XCTAssertTrue(app.buttons["reagentTokenOption_Quantity"].waitForExistence(timeout: 5))
        captureScreenshot(lineup: "steps-ios", name: "protocol-14-reagent-token-picker", caption: "Picking a property inserts the matching %id.property% token at the cursor.", in: app)

        waitUntilHittableAndTap(app.buttons["reagentTokenOption_Quantity"])
        stepDescField.typeText(" ")
        waitUntilHittableAndTap(app.buttons["insertReagentTokenButton"])
        waitUntilHittableAndTap(app.buttons["reagentTokenOption_Unit"])
        stepDescField.typeText(" ")
        waitUntilHittableAndTap(app.buttons["insertReagentTokenButton"])
        waitUntilHittableAndTap(app.buttons["reagentTokenOption_Name"])
        stepDescField.typeText(".")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "protocol-15-tokens-filled", caption: "A description built from literal text and inserted reagent tokens.", in: app)

        waitUntilHittableAndTap(app.buttons["addStepSaveButton"])
        XCTAssertTrue(waitForTextAppearing("LB Broth Medium", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-ios", name: "protocol-16-tokens-rendered", caption: "The saved step shows the resolved reagent values highlighted in place of the raw tokens.", in: app)

        let stepBack = app.navigationBars.buttons.element(boundBy: 0)
        if stepBack.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(stepBack)
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    @MainActor
    private func captureSessions(in app: XCUIApplication) {
        openTab("Sessions", in: app)

        waitUntilHittableAndTap(app.buttons["newStandaloneSessionButton"])
        let nameField = app.textFields["newSessionNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "session-01-create", caption: "New Session lets you name the run, set visibility, and attach protocols.", in: app)

        nameField.tap()
        nameField.typeText("Rab10 Starter Culture Run")
        dismissKeyboardIfPresent(in: app)
        let protocolPickRow = firstExisting(
            app.buttons.matching(identifier: "newSessionProtocolRow_Rab10 starter culture").firstMatch,
            findStaticText(containing: "Rab10 starter culture", in: app)
        )
        scrollDownUntilVisible(protocolPickRow, in: app)
        waitUntilHittableAndTap(protocolPickRow)
        captureScreenshot(lineup: "steps-ios", name: "session-02-filled", caption: "Naming the session and attaching the protocol to run.", in: app)

        waitUntilHittableAndTap(app.buttons["createSessionButton"])
        XCTAssertTrue(waitForTextAppearing("Transfer the selected colony", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "session-03-detail", caption: "A session opens with its attached protocol sections, steps, and timers.", in: app)

        let startTimerButton = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startStepTimerButton_")).firstMatch
        if startTimerButton.waitForExistence(timeout: 8) {
            scrollDownUntilVisible(startTimerButton, in: app)
            waitUntilHittableAndTap(startTimerButton)
            Thread.sleep(forTimeInterval: 2.0)
            captureScreenshot(lineup: "steps-ios", name: "session-04-timer-running", caption: "Starting a step timer counts down live with Stop and Reset controls.", in: app)
        }

        let addAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        scrollDownUntilVisible(addAnnotationButton, in: app)
        waitUntilHittableAndTap(addAnnotationButton)
        let textKind = app.buttons["annotationKind_text"]
        XCTAssertTrue(textKind.waitForExistence(timeout: 8))
        captureScreenshot(lineup: "steps-ios", name: "session-05-annotation-picker", caption: "Add Annotation lists text, photo, video, sketch, audio, and calculator types.", in: app)

        waitUntilHittableAndTap(textKind)
        let noteField = firstExisting(app.textViews["noteTextField"], app.textFields["noteTextField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 8))
        noteField.tap()
        noteField.typeText("Selected an isolated colony. Labelled the flask Rab10-01.")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "session-06-note-filled", caption: "Recording a step annotation in the Add Note sheet.", in: app)

        waitUntilHittableAndTap(app.buttons["saveNoteButton"])
        XCTAssertTrue(waitForTextAppearing("Selected an isolated colony", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "session-07-annotation-added", caption: "Saved annotations appear directly under the step they belong to.", in: app)

        popBackToTabs(in: app)
        XCTAssertTrue(waitForTextAppearing("Rab10 Starter Culture Run", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-ios", name: "sessions-list", caption: "Sessions: your lab notebook for running a protocol step by step.", in: app)
    }

    @MainActor
    private func captureJobs(in app: XCUIApplication) {
        openTab("Jobs", in: app)

        waitUntilHittableAndTap(app.buttons["newJobButton"])
        let jobNameField = app.textFields["newJobNameField"]
        XCTAssertTrue(jobNameField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "job-01-create", caption: "New Job names the run and chooses its job type.", in: app)

        jobNameField.tap()
        jobNameField.typeText("HEp-3 dormancy (PXD036453)")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "job-02-filled", caption: "Naming the job after the study it belongs to.", in: app)

        waitUntilHittableAndTap(app.buttons["createJobButton"])
        XCTAssertTrue(waitForTextAppearing("HEp-3 dormancy (PXD036453)", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-ios", name: "jobs-list", caption: "Jobs: submitting samples for instrument analysis and tracking metadata.", in: app)

        let jobRow = firstExisting(
            app.buttons["jobRow_HEp-3 dormancy (PXD036453)"],
            findStaticText(containing: "HEp-3 dormancy (PXD036453)", in: app)
        )
        waitUntilHittableAndTap(jobRow)
        let funderField = app.textFields["jobFunderField"]
        XCTAssertTrue(funderField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "job-03-draft", caption: "A new job opens as a draft, with Funding and Lab Group to fill in.", in: app)

        funderField.tap()
        funderField.typeText("NIH NCI")
        let costCenterField = app.textFields["jobCostCenterField"]
        costCenterField.tap()
        costCenterField.typeText("CC-4420")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "job-04-funding", caption: "Entering the funder and cost center before saving.", in: app)

        waitUntilHittableAndTap(app.buttons["saveJobDetailsButton"])
        Thread.sleep(forTimeInterval: 1.0)

        let labGroupRow = app.buttons["jobLabGroupRow_Translational Oncology Lab"]
        scrollDownUntilVisible(labGroupRow, in: app)
        waitUntilHittableAndTap(labGroupRow)
        let assignStaffButton = app.buttons["assignStaffButton"]
        XCTAssertTrue(assignStaffButton.waitForExistence(timeout: 10))
        scrollDownUntilVisible(assignStaffButton, in: app)
        waitUntilHittableAndTap(assignStaffButton)
        let staffRow = app.buttons["staffMemberRow_testuser"]
        XCTAssertTrue(staffRow.waitForExistence(timeout: 10))
        staffRow.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.4)
        waitUntilHittableAndTap(app.buttons["saveStaffAssignmentButton"])
        XCTAssertTrue(waitForTextAppearing("testuser", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "job-05-labgroup-staff", caption: "Lab group and assigned staff configured on the job.", in: app)

        let createTableButton = app.buttons["createMetadataFromTemplateButton"]
        scrollDownUntilVisible(createTableButton, in: app)
        XCTAssertTrue(createTableButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(createTableButton)
        let sampleCountField = app.textFields["metadataSampleCountField"]
        XCTAssertTrue(sampleCountField.waitForExistence(timeout: 10))
        replaceText(in: sampleCountField, with: "13", in: app)
        let categoryPicker = app.buttons["templateCategoryFilterPicker"]
        if categoryPicker.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(categoryPicker)
            let allOption = app.buttons["All"]
            if allOption.waitForExistence(timeout: 3) {
                waitUntilHittableAndTap(allOption)
            }
        }
        let templateRow = app.buttons["metadataTemplateRow_HEp-3 dormancy template"]
        if !templateRow.waitForExistence(timeout: 5) {
            let searchField = app.textFields["templateSearchField"]
            if searchField.exists {
                searchField.tap()
                searchField.typeText("HEp-3")
                dismissKeyboardIfPresent(in: app)
            }
        }
        XCTAssertTrue(templateRow.waitForExistence(timeout: 10))
        scrollDownUntilVisible(templateRow, in: app)
        waitUntilHittableAndTap(templateRow)
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "job-06-create-table", caption: "Creating the metadata table from a template with 13 samples.", in: app)

        waitUntilHittableAndTap(app.buttons["createMetadataTableButton"])
        let openEditor = app.buttons["openMetadataEditorButton"]
        Thread.sleep(forTimeInterval: 2.0)
        scrollDownUntilVisible(openEditor, in: app)
        XCTAssertTrue(openEditor.waitForExistence(timeout: 15))

        importCanonicalSDRFIntoLatestJobTable()

        scrollDownUntilVisible(openEditor, in: app)
        waitUntilHittableAndTap(openEditor)
        let exportMenu = app.descendants(matching: .any).matching(identifier: "exportMenu").firstMatch
        XCTAssertTrue(exportMenu.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
        captureScreenshot(lineup: "steps-ios", name: "job-07-metadata-populated", caption: "The metadata editor showing the populated SDRF sample rows.", in: app)

        waitUntilHittableAndTap(exportMenu)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-ios", name: "job-08-export-menu", caption: "Exporting the metadata table as an Excel spreadsheet or SDRF file.", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.4)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let doneButton = app.descendants(matching: .any).matching(identifier: "doneButton_metadata-table-detail").firstMatch
            if doneButton.waitForExistence(timeout: 5) {
                waitUntilHittableAndTap(doneButton)
            }
        } else {
            let backButton = app.navigationBars.buttons.element(boundBy: 0)
            if backButton.waitForExistence(timeout: 5) {
                waitUntilHittableAndTap(backButton)
            }
        }

        let submitButton = app.buttons["submitJobButton"]
        scrollUpUntilVisible(submitButton, in: app)
        XCTAssertTrue(submitButton.waitForExistence(timeout: 10))
        submitButton.tap()
        let disabledPredicate = NSPredicate(format: "enabled == false")
        let submitExpectation = expectation(for: disabledPredicate, evaluatedWith: submitButton)
        XCTAssertEqual(XCTWaiter.wait(for: [submitExpectation], timeout: 10), .completed)
        app.swipeDown()
        Thread.sleep(forTimeInterval: 0.4)
        app.swipeDown()
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertTrue(waitForTextAppearing("Submitted", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "job-09-submitted", caption: "After Submit, the job moves from Draft to Submitted.", in: app)

        popBackToTabs(in: app)
    }

    @MainActor
    private func captureInventory(in app: XCUIApplication) {
        openTab("Inventory", in: app)

        tapStorageAddItem("New Location", buttonIdentifier: "newStorageLocationButton", in: app)
        let locNameField = app.textFields["storageLocationNameField"]
        XCTAssertTrue(locNameField.waitForExistence(timeout: 10))
        locNameField.tap()
        locNameField.typeText("Proteomics Freezer")
        let typePicker = app.buttons["storageLocationTypePicker"]
        if typePicker.exists {
            waitUntilHittableAndTap(typePicker)
            let freezerOption = app.buttons["Freezer"]
            if freezerOption.waitForExistence(timeout: 3) {
                waitUntilHittableAndTap(freezerOption)
            }
        }
        let locDescField = app.textFields["storageLocationDescriptionField"]
        if locDescField.exists {
            locDescField.tap()
            locDescField.typeText("-80 C upright freezer in Room 312")
        }
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "storage-01-create-location", caption: "Creating a freezer storage location with its room description.", in: app)

        waitUntilHittableAndTap(app.buttons["saveStorageLocationButton"])
        let freezerRow = app.buttons["storageLocationRow_Proteomics Freezer"]
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "gui-ios", name: "inventory-storage", caption: "Storage: a hierarchy of locations and the reagents stored in them.", in: app)

        waitUntilHittableAndTap(freezerRow)
        Thread.sleep(forTimeInterval: 0.6)

        tapStorageAddItem("New Location", buttonIdentifier: "newStorageLocationButton", in: app)
        XCTAssertTrue(locNameField.waitForExistence(timeout: 10))
        locNameField.tap()
        locNameField.typeText("Shelf 2")
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["saveStorageLocationButton"])
        XCTAssertTrue(waitForTextAppearing("Shelf 2", in: app, timeout: 10))
        captureReagentAndInstruments(in: app)
    }

    @MainActor
    private func captureReagentAndInstruments(in app: XCUIApplication) {
        tapStorageAddItem("Add Reagent", buttonIdentifier: "addStoredReagentButton", in: app)
        let reagentNameField = app.textFields["newStoredReagentNameField"]
        XCTAssertTrue(reagentNameField.waitForExistence(timeout: 10))
        reagentNameField.tap()
        reagentNameField.typeText("Trypsin Gold (MS Grade)")
        let unitPicker = app.buttons["newStoredReagentUnitPicker"]
        if unitPicker.exists {
            waitUntilHittableAndTap(unitPicker)
            let ugOption = app.buttons["ug"]
            if ugOption.waitForExistence(timeout: 3) {
                waitUntilHittableAndTap(ugOption)
            }
        }
        let qtyField = app.textFields["newStoredReagentQuantityField"]
        qtyField.tap()
        qtyField.typeText("100")
        let lowStockField = app.textFields["newStoredReagentLowStockField"]
        for _ in 0..<4 {
            if lowStockField.exists, lowStockField.isHittable { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.52)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)))
            Thread.sleep(forTimeInterval: 0.35)
        }
        if lowStockField.exists && lowStockField.isHittable {
            lowStockField.tap()
            lowStockField.typeText("20")
        }
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "storage-02-add-reagent", caption: "Adding Trypsin Gold with its unit, quantity, and low stock threshold.", in: app)

        waitUntilHittableAndTap(app.buttons["saveStoredReagentButton"])
        let reagentRow = app.descendants(matching: .any).matching(identifier: "storedReagentRow_Trypsin Gold (MS Grade)").firstMatch
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "storage-03-location-detail", caption: "Inside a storage location, showing its sub-location and stored reagent.", in: app)

        waitUntilHittableAndTap(reagentRow)
        let recordActionButton = app.buttons["recordActionButton"]
        scrollDownUntilVisible(recordActionButton, in: app)
        XCTAssertTrue(recordActionButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(recordActionButton)
        let actionTypePicker = app.segmentedControls["reagentActionTypePicker"]
        if actionTypePicker.waitForExistence(timeout: 3) {
            let reserveButton = actionTypePicker.buttons["Reserve"]
            if reserveButton.exists { reserveButton.tap() }
        }
        let actionQtyField = app.textFields["reagentActionQuantityField"]
        XCTAssertTrue(actionQtyField.waitForExistence(timeout: 5))
        actionQtyField.tap()
        actionQtyField.typeText("20")
        let actionNotesField = firstExisting(app.textFields["reagentActionNotesField"], app.textViews["reagentActionNotesField"])
        if actionNotesField.exists {
            actionNotesField.tap()
            actionNotesField.typeText("HEp-3 digestion run 1")
        }
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["saveReagentActionButton"])
        XCTAssertTrue(waitForTextAppearing("80", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "storage-04-reagent-detail", caption: "Recording a reagent reservation updates Current Quantity and logs History.", in: app)

        popBackToTabs(in: app)

        let picker = app.segmentedControls["inventorySectionPicker"].exists
            ? app.segmentedControls["inventorySectionPicker"]
            : app.otherElements["inventorySectionPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(picker.buttons["Instruments"])
        XCTAssertTrue(waitForTextAppearing("LTQ Orbitrap Velos", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-ios", name: "inventory-instruments", caption: "Instruments available for booking in the lab.", in: app)

        let instrumentRow = firstExisting(
            app.buttons["LTQ Orbitrap Velos"],
            findStaticText(containing: "LTQ Orbitrap Velos", in: app)
        )
        waitUntilHittableAndTap(instrumentRow)
        XCTAssertTrue(app.buttons["bookInstrumentButton"].waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "instrument-01-detail", caption: "Instrument detail shows description, bookings, metadata, and maintenance logs.", in: app)

        waitUntilHittableAndTap(app.buttons["bookInstrumentButton"])
        let bookingDescField = firstExisting(app.textFields["bookingDescriptionField"], app.textViews["bookingDescriptionField"])
        XCTAssertTrue(bookingDescField.waitForExistence(timeout: 8))
        bookingDescField.tap()
        bookingDescField.typeText("HEp-3 dormancy LC-MS/MS batch 1")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "instrument-02-book", caption: "Booking an instrument with its start time and run description.", in: app)
        waitUntilHittableAndTap(app.buttons["saveBookingButton"])
        XCTAssertTrue(waitForTextAppearing("HEp-3 dormancy LC-MS/MS batch 1", in: app, timeout: 10))

        waitUntilHittableAndTap(app.buttons["logMaintenanceButton"])
        let maintDescField = firstExisting(app.textFields["maintenanceDescriptionField"], app.textViews["maintenanceDescriptionField"])
        XCTAssertTrue(maintDescField.waitForExistence(timeout: 8))
        maintDescField.tap()
        maintDescField.typeText("Orbitrap mass calibration")
        let maintNotesField = firstExisting(app.textFields["maintenanceNotesField"], app.textViews["maintenanceNotesField"])
        if maintNotesField.exists {
            maintNotesField.tap()
            maintNotesField.typeText("Pierce ESI positive ion mix, within 1 ppm.")
        }
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "instrument-03-maintenance", caption: "Logging a routine maintenance calibration entry.", in: app)
        waitUntilHittableAndTap(app.buttons["saveMaintenanceLogButton"])
        let maintEntry = findStaticText(containing: "Orbitrap mass calibration", in: app)
        scrollDownInLowerHalf(untilVisible: maintEntry, in: app)
        captureInstrumentMetadataSteps(in: app)
    }

    @MainActor
    private func captureInstrumentMetadataSteps(in app: XCUIApplication) {
        let addMetadataButton = app.buttons["addMetadataFieldButton"]
        scrollDownInLowerHalf(untilVisible: addMetadataButton, in: app)
        XCTAssertTrue(addMetadataButton.waitForExistence(timeout: 10))
        addMetadataButton.tap()
        let colSearchField = app.textFields["addColumnSearchField"]
        XCTAssertTrue(colSearchField.waitForExistence(timeout: 8))
        colSearchField.tap()
        colSearchField.typeText("instrument")
        let instrumentGroupRow = app.buttons["addColumnGroupRow_comment[instrument]"]
        XCTAssertTrue(instrumentGroupRow.waitForExistence(timeout: 10))
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "instrument-04-add-metadata", caption: "Searching SDRF column templates for comment[instrument].", in: app)

        waitUntilHittableAndTap(instrumentGroupRow)
        let msProteomicsOption = app.buttons["addColumnSchemaOption_ms-proteomics"]
        if msProteomicsOption.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(msProteomicsOption)
        }
        Thread.sleep(forTimeInterval: 1.5)

        let instrumentColRow = app.buttons["metadataColumnRow_comment[instrument]"]
        if !instrumentColRow.waitForExistence(timeout: 5) {
            scrollDownInLowerHalf(untilVisible: instrumentColRow, in: app)
        }
        XCTAssertTrue(instrumentColRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(instrumentColRow)

        let valueField = firstExisting(app.textFields["metadataValueField"], app.textViews["metadataValueField"])
        XCTAssertTrue(valueField.waitForExistence(timeout: 10))
        valueField.tap()
        valueField.typeText("Velos")
        let velosSuggestion = app.buttons["ontologySuggestionRow_LTQ Orbitrap Velos"]
        XCTAssertTrue(velosSuggestion.waitForExistence(timeout: 15))
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "instrument-05-metadata-autocomplete", caption: "Typing Velos shows live PSI-MS ontology suggestions with accession numbers.", in: app)

        waitUntilHittableAndTap(velosSuggestion)
        XCTAssertTrue(waitForTextAppearing("NT=LTQ Orbitrap Velos;AC=MS:1001742", in: app, timeout: 5) || ((valueField.value as? String)?.contains("MS:1001742") == true))
        captureScreenshot(lineup: "steps-ios", name: "instrument-06-metadata-filled", caption: "Selecting LTQ Orbitrap Velos fills in the formatted SDRF value NT=LTQ Orbitrap Velos;AC=MS:1001742.", in: app)

        waitUntilHittableAndTap(app.buttons["saveMetadataValueButton"])
        let savedTerm = findStaticText(containing: "NT=LTQ Orbitrap Velos;AC=MS:1001742", in: app)
        scrollDownInLowerHalf(untilVisible: savedTerm, in: app)
        XCTAssertTrue(waitForTextAppearing("NT=LTQ Orbitrap Velos;AC=MS:1001742", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "instrument-07-metadata-saved", caption: "The saved SDRF instrument term appears under Metadata alongside bookings and maintenance.", in: app)
    }

    @MainActor
    private func captureFavourites(in app: XCUIApplication) {
        openTab("Jobs", in: app)
        let jobRow = firstExisting(
            app.buttons["jobRow_HEp-3 dormancy (PXD036453)"],
            findStaticText(containing: "HEp-3 dormancy (PXD036453)", in: app)
        )
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)

        let commentRow = app.buttons["metadataColumnRow_comment[tool metadata]"]
        scrollDownUntilVisible(commentRow, in: app)
        XCTAssertTrue(commentRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(commentRow)

        let scopePicker = firstExisting(app.segmentedControls["favouriteScopePicker"], app.otherElements["favouriteScopePicker"])
        XCTAssertTrue(scopePicker.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "favourite-01-dialog", caption: "The Favourites section in the metadata value editor, with Personal, Lab Group and Global scopes.", in: app)

        let displayNameField = app.textFields["favouriteDisplayNameField"]
        XCTAssertTrue(displayNameField.waitForExistence(timeout: 5))
        displayNameField.tap()
        displayNameField.typeText("SDRF tool version")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "favourite-02-displayname", caption: "An optional display name makes a favourite easier to recognise later.", in: app)

        waitUntilHittableAndTap(app.buttons["addFavourite_Personal"])
        Thread.sleep(forTimeInterval: 0.8)
        captureScreenshot(lineup: "steps-ios", name: "favourite-03-added", caption: "Add Current Value to Personal saves the favourite; it's now listed for this column.", in: app)

        waitUntilHittableAndTap(app.buttons["manageFavouritesButton"])
        XCTAssertTrue(waitForTextAppearing("My Favourites", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-ios", name: "favourite-04-management", caption: "My Favourites lists personal, lab group and global favourites, with a delete action for each.", in: app)
    }

    @MainActor
    private func captureStorageParity(in app: XCUIApplication) {
        openTab("Inventory", in: app)

        let freezerRow = app.buttons["storageLocationRow_Proteomics Freezer"]
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(freezerRow)
        Thread.sleep(forTimeInterval: 0.6)

        let optionsMenu = app.buttons["storageLocationOptionsMenu"]
        XCTAssertTrue(optionsMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(optionsMenu)
        let manageAccessItem = app.buttons["manageStorageAccessButton"]
        XCTAssertTrue(manageAccessItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(manageAccessItem)
        let labGroupRow = app.buttons["Translational Oncology Lab"]
        XCTAssertTrue(labGroupRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(labGroupRow)
        captureScreenshot(lineup: "steps-ios", name: "storage-05-location-access", caption: "Manage Access on a storage location chooses the lab groups whose members can use it and everything inside it.", in: app)
        waitUntilHittableAndTap(app.buttons["Cancel"])

        let reagentRow = app.buttons["storedReagentRow_Trypsin Gold (MS Grade)"]
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(reagentRow)

        let moreMenu = app.buttons["storedReagentMoreMenu"]
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)
        let manageReagentAccessItem = app.buttons["manageStoredReagentAccessButton"]
        XCTAssertTrue(manageReagentAccessItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(manageReagentAccessItem)
        let shareableToggle = app.switches["reagentAccessShareableToggle"]
        XCTAssertTrue(shareableToggle.waitForExistence(timeout: 10))
        let reagentLabGroupRow = app.buttons["Translational Oncology Lab"]
        XCTAssertTrue(reagentLabGroupRow.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(reagentLabGroupRow)
        captureScreenshot(lineup: "steps-ios", name: "storage-06-reagent-access", caption: "Manage Access on a stored reagent shares it with chosen lab groups, specific users, or everyone, beyond its owner.", in: app)
        waitUntilHittableAndTap(app.buttons["Cancel"])

        waitUntilHittableAndTap(app.buttons["storedReagentMoreMenu"])
        let editItem = app.buttons["editStoredReagentButton"]
        XCTAssertTrue(editItem.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(editItem)
        let barcodeField = app.textFields["editStoredReagentBarcodeField"]
        XCTAssertTrue(barcodeField.waitForExistence(timeout: 10))
        barcodeField.tap()
        barcodeField.typeText("7901234567890")
        dismissKeyboardIfPresent(in: app)
        captureScreenshot(lineup: "steps-ios", name: "storage-07-reagent-edit", caption: "Editing a stored reagent updates its storage location, molecular weight, barcode, expiration, low stock threshold, notes, and sharing, or deletes it.", in: app)
        waitUntilHittableAndTap(app.buttons["Cancel"])

        let addMetadataButton = app.buttons["addMetadataFieldButton"]
        scrollDownUntilVisible(addMetadataButton, in: app)
        XCTAssertTrue(addMetadataButton.waitForExistence(timeout: 10))

        let reductionColRow = app.buttons["metadataColumnRow_comment[reduction reagent]"]
        if !reductionColRow.waitForExistence(timeout: 2) {
            waitUntilHittableAndTap(addMetadataButton)
            let colSearchField = app.textFields["addColumnSearchField"]
            XCTAssertTrue(colSearchField.waitForExistence(timeout: 8))
            colSearchField.tap()
            colSearchField.typeText("reduction reagent")
            let reductionGroupRow = app.buttons["addColumnGroupRow_comment[reduction reagent]"]
            XCTAssertTrue(reductionGroupRow.waitForExistence(timeout: 10))
            dismissKeyboardIfPresent(in: app)
            captureScreenshot(lineup: "steps-ios", name: "storage-08-reagent-metadata-search", caption: "Searching SDRF column templates for comment[reduction reagent], the same way as on instruments.", in: app)

            waitUntilHittableAndTap(reductionGroupRow)
            let msProteomicsOption = app.buttons["addColumnSchemaOption_ms-proteomics"]
            if msProteomicsOption.waitForExistence(timeout: 5) {
                waitUntilHittableAndTap(msProteomicsOption)
            }
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(reductionColRow.waitForExistence(timeout: 10))
            waitUntilHittableAndTap(reductionColRow)
            let valueField = firstExisting(app.textFields["metadataValueField"], app.textViews["metadataValueField"])
            XCTAssertTrue(valueField.waitForExistence(timeout: 10))
            valueField.tap()
            valueField.typeText("DTT")
            let dttSuggestion = app.buttons["ontologySuggestionRow_Dithiothreitol (DTT)"]
            XCTAssertTrue(dttSuggestion.waitForExistence(timeout: 15))
            dismissKeyboardIfPresent(in: app)
            captureScreenshot(lineup: "steps-ios", name: "storage-09-reagent-metadata-autocomplete", caption: "Typing DTT shows live MS ontology suggestions for reduction reagents.", in: app)

            waitUntilHittableAndTap(dttSuggestion)
            XCTAssertTrue(waitForTextAppearing("NT=Dithiothreitol (DTT);AC=PRIDE:0000608", in: app, timeout: 5) || ((valueField.value as? String)?.contains("PRIDE:0000608") == true))
            captureScreenshot(lineup: "steps-ios", name: "storage-10-reagent-metadata-filled", caption: "Selecting Dithiothreitol (DTT) fills in the formatted SDRF value NT=Dithiothreitol (DTT);AC=PRIDE:0000608.", in: app)

            waitUntilHittableAndTap(app.buttons["saveMetadataValueButton"])
            Thread.sleep(forTimeInterval: 0.8)
        } else {
            scrollDownUntilVisible(reductionColRow, in: app)
            captureScreenshot(lineup: "steps-ios", name: "storage-10-reagent-metadata-filled", caption: "Selecting Dithiothreitol (DTT) fills in the formatted SDRF value NT=Dithiothreitol (DTT);AC=PRIDE:0000608.", in: app)
        }

        popBackToTabs(in: app)
    }

    @MainActor
    private func captureTimers(in app: XCUIApplication) {
        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let startTimerButtons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startStepTimerButton_"))
        XCTAssertTrue(startTimerButtons.firstMatch.waitForExistence(timeout: 10))
        let timerSuffix = String(startTimerButtons.firstMatch.identifier.dropFirst("startStepTimerButton_".count))
        let startTimerButton = app.buttons["startStepTimerButton_\(timerSuffix)"]
        scrollDownUntilVisible(startTimerButton, in: app)
        captureScreenshot(lineup: "steps-ios", name: "timer-01-step", caption: "A timed protocol step displays its duration alongside Start Timer.", in: app)

        waitUntilHittableAndTap(startTimerButton)
        let stopTimerButton = app.buttons["stopStepTimerButton_\(timerSuffix)"]
        XCTAssertTrue(stopTimerButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2.5)
        captureScreenshot(lineup: "steps-ios", name: "timer-02-running", caption: "Starting the timer counts down live with Stop and Reset controls and a pulsing running indicator.", in: app)

        waitUntilHittableAndTap(stopTimerButton)
        XCTAssertTrue(startTimerButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(lineup: "steps-ios", name: "timer-03-paused", caption: "Stopping the timer holds the remaining countdown, ready to Resume or Reset.", in: app)

        let resetTimerButton = app.buttons["resetStepTimerButton_\(timerSuffix)"]
        XCTAssertTrue(resetTimerButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(resetTimerButton)
        let confirmReset = app.buttons["confirmResetTimerButton_\(timerSuffix)"]
        XCTAssertTrue(confirmReset.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(confirmReset)
        Thread.sleep(forTimeInterval: 1.0)
        captureScreenshot(lineup: "steps-ios", name: "timer-04-reset", caption: "Reset restores the timer to the step's original 240:00 duration.", in: app)
    }

    @MainActor
    private func revealBenchConfirmation(in app: XCUIApplication) {
        let confirm = app.buttons.matching(identifier: "benchConfirmButton").firstMatch
        let field = app.textFields["benchCommandTextField"]
        guard confirm.exists, field.exists, confirm.frame.maxY > field.frame.minY - 8 else { return }
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let dragEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
        dragStart.press(forDuration: 0.05, thenDragTo: dragEnd)
        Thread.sleep(forTimeInterval: 0.5)
    }

    @MainActor
    private func moveBenchToTimedStep(in app: XCUIApplication) {
        let instructions = app.descendants(matching: .any)["benchStepInstructions"]
        XCTAssertTrue(instructions.waitForExistence(timeout: 10))
        let timedStep = NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Step 2 of", "Step 2 of")
        func onTimedStep() -> Bool {
            app.descendants(matching: .any).matching(timedStep).firstMatch.exists
        }
        if onTimedStep() { return }
        let nextStep = app.buttons["benchNextStepButton"]
        XCTAssertTrue(nextStep.waitForExistence(timeout: 10))
        nextStep.tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in onTimedStep() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 10), .completed)
    }

    @MainActor
    private func captureBenchMode(in app: XCUIApplication) {
        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        let openBenchButton = app.buttons["openBenchModeButton"]
        XCTAssertTrue(openBenchButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(openBenchButton)
        XCTAssertTrue(app.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        moveBenchToTimedStep(in: app)
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-01-open",
            caption: "Bench Mode displays the active protocol step, its reagents, an embedded timer, status bar, and push-to-talk controls.",
            in: app
        )

        let commandField = app.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        replaceText(in: commandField, with: "Note: culture fully opaque in the morning", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])
        XCTAssertTrue(waitForTextAppearing("culture fully opaque in the morning", in: app, timeout: 10))

        replaceText(in: commandField, with: "Start timer", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])
        XCTAssertTrue(waitForTextAppearing("Timer started", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 1.0)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-02-command-timer",
            caption: "Voice or typed commands update timers and append timestamped step notes offline, logged in the command audit trail.",
            in: app
        )

        replaceText(in: commandField, with: "Reset timer", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])
        Thread.sleep(forTimeInterval: 0.5)

        replaceText(in: commandField, with: "Variation: shaken at 200 rpm instead of 180", in: app)
        dismissKeyboardIfPresent(in: app)
        waitUntilHittableAndTap(app.buttons["benchRunCommandButton"])
        let confirmButton = app.buttons["benchConfirmButton"]
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        revealBenchConfirmation(in: app)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-03-confirmation",
            caption: "State-changing commands such as variations, reagent deductions, and metadata edits require explicit Confirm or Cancel approval.",
            in: app
        )

        waitUntilHittableAndTap(confirmButton)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(confirmButton.exists)

        let verbosityMenu = app.buttons["benchVerbosityMenu"]
        XCTAssertTrue(verbosityMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(verbosityMenu)
        XCTAssertTrue(waitForTextAppearing("Full Readback", in: app, timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-04-controls-menu",
            caption: "Switch audio feedback verbosity, toggle on-device wake word, and adjust lab noise sensitivity directly inside Bench Mode.",
            in: app
        )

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.4)

        let focusModeButton = app.buttons["benchFocusModeButton"]
        waitUntilHittableAndTap(focusModeButton)
        XCTAssertTrue(app.buttons["benchFocusPushToTalkButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["benchStepCompleteToggle"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-focus-mode",
            caption: "Focus Mode keeps the step, its timer and one large Speak button, with Check Off and step navigation under the step title.",
            in: app
        )
        waitUntilHittableAndTap(focusModeButton)
        XCTAssertTrue(app.textFields["benchCommandTextField"].waitForExistence(timeout: 5))

        waitUntilHittableAndTap(app.buttons["closeBenchModeButton"])
        Thread.sleep(forTimeInterval: 0.6)
        popBackToTabs(in: app)

        let settingsButton = firstExisting(app.buttons["settingsButton"], app.navigationBars.buttons["Settings"])
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(settingsButton)
        let transcriptionRow = firstExisting(
            app.buttons["settingsSidebarItem_transcription"],
            app.staticTexts["Transcription"],
            app.cells["settingsSidebarItem_transcription"]
        )
        scrollDownUntilVisible(transcriptionRow, in: app)
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        let wakeWordField = app.textFields["wakeWordPhraseField"]
        scrollDownUntilVisible(wakeWordField, in: app)
        XCTAssertTrue(wakeWordField.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-ios",
            name: "bench-05-settings",
            caption: "Settings > Transcription lets you download the offline sherpa-onnx wake-word model, customize the wake phrase, choose lab noise sensitivity, and add domain vocabulary.",
            in: app
        )
    }

    private func importCanonicalSDRFIntoLatestJobTable() {
        guard let sdrfData = try? Data(contentsOf: URL(fileURLWithPath: sdrfFixturePath)) else {
            XCTFail("Missing canonical SDRF fixture at \(sdrfFixturePath)")
            return
        }
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            defer { semaphore.signal() }
            do {
                let loginURL = URL(string: baseURL + "auth/login/")!
                var loginReq = URLRequest(url: loginURL)
                loginReq.httpMethod = "POST"
                loginReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                loginReq.httpBody = try JSONSerialization.data(withJSONObject: ["username": "testuser", "password": "testuser123"])
                let (loginData, _) = try await URLSession.shared.data(for: loginReq)
                let loginObj = try JSONSerialization.jsonObject(with: loginData) as? [String: Any]
                guard let token = loginObj?["access_token"] as? String else { return }

                var jobsReq = URLRequest(url: URL(string: baseURL + "instrument-jobs/")!)
                jobsReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                let (jobsData, _) = try await URLSession.shared.data(for: jobsReq)
                let jobsObj = try JSONSerialization.jsonObject(with: jobsData) as? [String: Any]
                let results = jobsObj?["results"] as? [[String: Any]] ?? []
                guard let tableID = results.first(where: { ($0["job_name"] as? String) == "HEp-3 dormancy (PXD036453)" })?["metadata_table"] as? Int else {
                    return
                }

                let boundary = "CupcakeBoundary\(UUID().uuidString)"
                var body = Data()
                func appendField(_ name: String, _ value: String) {
                    body.append("--\(boundary)\r\n".data(using: .utf8)!)
                    body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
                    body.append("\(value)\r\n".data(using: .utf8)!)
                }
                appendField("metadata_table_id", "\(tableID)")
                appendField("replace_existing", "true")
                body.append("--\(boundary)\r\n".data(using: .utf8)!)
                body.append("Content-Disposition: form-data; name=\"file\"; filename=\"PXD019185_PXD018883.sdrf.tsv\"\r\n".data(using: .utf8)!)
                body.append("Content-Type: text/tab-separated-values\r\n\r\n".data(using: .utf8)!)
                body.append(sdrfData)
                body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

                var importReq = URLRequest(url: URL(string: baseURL + "metadata-management/import_sdrf_file/")!)
                importReq.httpMethod = "POST"
                importReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                importReq.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
                importReq.httpBody = body
                _ = try await URLSession.shared.data(for: importReq)
            } catch {
            }
        }
        _ = semaphore.wait(timeout: .now() + 30)
    }

    @MainActor
    private func tapStorageAddItem(_ label: String, buttonIdentifier: String, in app: XCUIApplication) {
        let menu = app.buttons["storageAddMenu"]
        if menu.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(menu)
            let item = firstExisting(app.buttons[buttonIdentifier], app.buttons[label])
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            waitUntilHittableAndTap(item)
            return
        }
        let direct = app.buttons[buttonIdentifier]
        XCTAssertTrue(direct.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(direct)
    }

    @MainActor
    private func tapOverflowItem(_ label: String, identifier: String, in app: XCUIApplication) {
        let more = firstExisting(app.navigationBars.buttons["More"], app.buttons["More"], app.buttons["more toolbar items"])
        if more.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(more)
            let item = firstExisting(app.buttons[identifier], app.buttons[label])
            if item.waitForExistence(timeout: 5) {
                waitUntilHittableAndTap(item)
            }
        }
    }

    @MainActor
    private func openTab(_ label: String, in app: XCUIApplication) {
        let tab = app.buttons["tab_\(label)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        for _ in 0..<3 {
            waitUntilHittableAndTap(tab)
            Thread.sleep(forTimeInterval: 0.5)
            if app.navigationBars[label].exists || (label == "Inventory" && (app.segmentedControls["inventorySectionPicker"].exists || app.buttons["storageAddMenu"].exists)) {
                return
            }
        }
    }

    @MainActor
    private func popBackToTabs(in app: XCUIApplication) {
        for _ in 0..<6 {
            if app.buttons["tab_Protocols"].exists || app.buttons["tab_Sessions"].exists {
                return
            }
            let backButton = app.navigationBars.buttons.element(boundBy: 0)
            guard backButton.waitForExistence(timeout: 1) else { return }
            waitUntilHittableAndTap(backButton, timeout: 1)
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    @MainActor
    private func dismissKeyboardIfPresent(in app: XCUIApplication) {
        let continueTip = app.buttons["Continue"]
        if continueTip.waitForExistence(timeout: 0.5) {
            continueTip.tap()
        }
        if app.keyboards.element.exists {
            let returnKey = firstExisting(app.keyboards.buttons["Return"], app.keyboards.buttons["Done"], app.keyboards.buttons["search"], app.keyboards.buttons["Search"])
            if returnKey.exists, returnKey.isHittable {
                returnKey.tap()
                Thread.sleep(forTimeInterval: 0.3)
            }
            if app.keyboards.element.exists {
                app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
    }

    @MainActor
    private func dismissTopSheet(in app: XCUIApplication) {
        let doneButton = app.buttons["Done"]
        if doneButton.waitForExistence(timeout: 3) {
            doneButton.tap()
            Thread.sleep(forTimeInterval: 0.4)
            return
        }
        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) {
            cancelButton.tap()
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    @MainActor
    private func captureScreenshot(lineup: String, name: String, caption: String, in app: XCUIApplication) {
        let okButton = firstExisting(app.alerts.buttons["OK"], app.sheets.buttons["OK"])
        if okButton.exists {
            okButton.tap()
            Thread.sleep(forTimeInterval: 0.4)
        }
        let attachmentName = "\(lineup)--\(name)"
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
        captions[attachmentName] = ManualShotEntry(lineup: lineup, name: name, caption: caption)
    }

    @MainActor
    private func signIn(_ app: XCUIApplication, username: String = "testuser", password: String = "testuser123") {
        let serverURLField = app.textFields["serverURLField"]
        XCTAssertTrue(serverURLField.waitForExistence(timeout: 15))
        replaceText(in: serverURLField, with: baseURL, in: app)

        let usernameField = app.textFields["usernameField"]
        usernameField.tap()
        usernameField.typeText(username)

        let passwordField = app.secureTextFields["passwordField"]
        passwordField.tap()
        passwordField.typeText(password)

        app.buttons["signInButton"].tap()
        dismissSavePasswordPrompt(waitingUpTo: 3)
        let preloadNotNow = app.alerts.buttons["Not Now"]
        if preloadNotNow.waitForExistence(timeout: 3) {
            preloadNotNow.tap()
        }
    }

    @MainActor
    private func waitForSignInSyncToFinish(in app: XCUIApplication, timeout: TimeInterval = 30) {
        let bannerQuery = app.staticTexts.matching(NSPredicate(format: "identifier == %@", "syncProgressBanner"))
        let deadline = Date().addingTimeInterval(timeout)
        var consecutiveAbsences = 0
        while Date() < deadline {
            if bannerQuery.firstMatch.exists {
                consecutiveAbsences = 0
            } else {
                consecutiveAbsences += 1
                if consecutiveAbsences >= 20 { return }
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    @MainActor
    private func replaceText(in field: XCUIElement, with newText: String, in app: XCUIApplication) {
        let placeholder = field.placeholderValue
        func matchesTarget() -> Bool {
            let current = field.value as? String
            if newText.isEmpty { return current == nil || current == "" || current == placeholder }
            return current == newText
        }
        let priorValue = field.value as? String
        let hasRealPriorContent = priorValue.map { !$0.isEmpty && $0 != newText && $0 != placeholder } ?? false
        if !hasRealPriorContent {
            waitUntilHittableAndTap(field)
            field.typeText(newText)
            if matchesTarget() { return }
        }
        for _ in 0..<5 {
            if matchesTarget() { return }
            waitUntilHittableAndTap(field)
            Thread.sleep(forTimeInterval: 0.4)
            waitUntilHittableAndTap(field)
            Thread.sleep(forTimeInterval: 0.3)
            waitUntilHittableAndTap(field)
            let selectAllItem = app.menuItems["Select All"]
            let cutItem = app.menuItems["Cut"]
            let alreadySelected = firstExisting(selectAllItem, cutItem)
            guard alreadySelected.waitForExistence(timeout: 3) else { continue }
            if selectAllItem.exists { selectAllItem.tap() }
            if newText.isEmpty {
                field.typeText("\u{8}")
            } else {
                field.typeText(newText)
            }
            if matchesTarget() { return }
        }
        XCTAssertTrue(matchesTarget())
    }

    @MainActor
    private func firstExisting(_ candidates: XCUIElement...) -> XCUIElement {
        for candidate in candidates where candidate.exists {
            return candidate
        }
        return candidates[0]
    }

    @MainActor
    private func waitUntilHittableAndTap(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !element.isHittable {
            Thread.sleep(forTimeInterval: 0.1)
        }
        Thread.sleep(forTimeInterval: 0.25)
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    private func findStaticText(containing substring: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", substring, substring)).firstMatch
    }

    @MainActor
    private func waitForTextAppearing(_ substring: String, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", substring, substring)
        if app.staticTexts.matching(predicate).firstMatch.waitForExistence(timeout: timeout) {
            return true
        }
        return app.buttons.matching(predicate).firstMatch.exists
    }

    @MainActor
    private func scrollDownUntilVisible(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 6) {
        for _ in 0..<maxSwipes {
            if element.exists, element.isHittable { return }
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func scrollUpUntilVisible(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 6) {
        for _ in 0..<maxSwipes {
            if element.exists, element.isHittable { return }
            app.swipeDown()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func scrollUpInLowerHalf(untilVisible element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 12) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        for _ in 0..<maxSwipes {
            if element.exists, element.isHittable { return }
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.35)
        }
    }

    @MainActor
    private func scrollDownInLowerHalf(untilVisible element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        for _ in 0..<maxSwipes {
            if element.exists, element.isHittable { return }
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.35)
        }
    }
}
#endif
