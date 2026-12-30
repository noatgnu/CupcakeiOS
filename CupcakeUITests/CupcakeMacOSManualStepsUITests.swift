import XCTest

#if os(macOS)
import AppKit

final class CupcakeMacOSManualStepsUITests: XCTestCase {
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
    func testCaptureMacOSManualSteps() throws {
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
    func testCaptureDeviceDownloadsManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-downloads"]
        app.launch()
        signIn(app)
        waitForSignInSyncToFinish(in: app)

        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] %@ OR title CONTAINS[c] %@", "settings", "Settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        let transcriptionRow = firstExisting(
            settingsWindow.buttons["settingsSidebarItem_transcription"],
            settingsWindow.staticTexts["Transcription"],
            app.staticTexts["Transcription"]
        )
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)

        let downloadButton = settingsWindow.buttons["downloadWakeWordModelButton"]
        let deleteButton = settingsWindow.buttons["deleteWakeWordModelButton"]
        XCTAssertTrue(downloadButton.waitForExistence(timeout: 10) || deleteButton.exists)
        let settingsAnchor = settingsWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        let wakeWordControl = deleteButton.exists ? deleteButton : downloadButton
        for _ in 0..<8 where !wakeWordControl.isHittable {
            settingsAnchor.scroll(byDeltaX: 0, deltaY: -200)
            Thread.sleep(forTimeInterval: 0.3)
        }
        if deleteButton.exists {
            waitUntilHittableAndTap(deleteButton)
            XCTAssertTrue(downloadButton.waitForExistence(timeout: 10))
        }
        waitUntilHittableAndTap(downloadButton)
        let inlineStatus = settingsWindow.descendants(matching: .any)["wakeWordDownloadStatus"]
        XCTAssertTrue(inlineStatus.waitForExistence(timeout: 10), "Settings should show the queued wake-word download")
        captureScreenshot(lineup: "steps-macos", name: "downloads-01-settings", caption: "A model download started from Settings > Transcription runs in the on-device download queue.", window: settingsWindow, in: app)
        settingsWindow.typeKey("w", modifierFlags: .command)

        let asyncTasksItem = app.menuBars.menuBarItems["Window"].menuItems["Async Tasks"]
        app.menuBars.menuBarItems["Window"].click()
        XCTAssertTrue(asyncTasksItem.waitForExistence(timeout: 5))
        asyncTasksItem.click()
        let tasksWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] %@ OR title BEGINSWITH %@", "async-task-center", "Async Tasks")).firstMatch
        XCTAssertTrue(tasksWindow.waitForExistence(timeout: 10))

        let key = "wakeword:default"
        let status = tasksWindow.staticTexts["deviceDownloadStatus_\(key)"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "The download should be listed under On this device")
        let statusText = { (status.value as? String ?? "") + status.label }
        XCTAssertTrue(statusText().contains("Paused"), "Expected Paused, got \(statusText())")
        XCTAssertTrue(tasksWindow.switches["deviceDownloadWifiOnly_\(key)"].exists || tasksWindow.checkBoxes["deviceDownloadWifiOnly_\(key)"].exists)
        captureScreenshot(lineup: "steps-macos", name: "downloads-02-task-center", caption: "Async Tasks lists downloads on this device above the server tasks, with Pause, Resume, Cancel and an Only on Wi-Fi switch.", window: tasksWindow, in: app)

        let resume = tasksWindow.buttons["resumeDeviceDownload_\(key)"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.click()
        let finished = NSPredicate(format: "exists == false")
        expectation(for: finished, evaluatedWith: status)
        waitForExpectations(timeout: 120)
        tasksWindow.typeKey("w", modifierFlags: .command)

        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        let reopenedTranscriptionRow = firstExisting(
            settingsWindow.buttons["settingsSidebarItem_transcription"],
            settingsWindow.staticTexts["settingsSidebarItem_transcription"]
        )
        XCTAssertTrue(reopenedTranscriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(reopenedTranscriptionRow)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 10) || downloadButton.exists)
        for _ in 0..<8 where !deleteButton.isHittable && !downloadButton.isHittable {
            settingsAnchor.scroll(byDeltaX: 0, deltaY: -200)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(deleteButton.exists, "The wake-word model should be installed after the queued download finishes")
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

        let settingsWindow = chooseWhisperKitBaseModel(in: app)
        addDictationTerm("LRRK2", spokenForm: "lark two", scope: "global", window: settingsWindow, in: app)
        captureScreenshot(lineup: "steps-macos", name: "dictation-01-my-terms", caption: "My Dictation Terms in Settings > Transcription, with a spoken form under Said as.", window: settingsWindow, in: app)
        settingsWindow.typeKey("w", modifierFlags: .command)

        openTab("Jobs", in: app)
        waitUntilHittableAndTap(app.buttons["projectsLink"])
        let projectsSheet = app.sheets.firstMatch
        XCTAssertTrue(projectsSheet.waitForExistence(timeout: 10))
        let projectRow = projectsSheet.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND value == %@", "project.row.", "HEp-3 dormancy study"
        )).firstMatch
        XCTAssertTrue(projectRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(projectRow)
        addDictationTerm("western blot", spokenForm: nil, scope: "project", window: projectsSheet, in: app)
        captureScreenshot(lineup: "steps-macos", name: "dictation-02-project-terms", caption: "A project's Dictation Terms are shared with everyone in the project.", window: projectsSheet, in: app)
        let projectsDone = projectsSheet.buttons["Done"]
        XCTAssertTrue(projectsDone.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(projectsDone)

        openTab("Protocols", in: app)
        let protocolRow = findStaticText(containing: "Expression and purification of Rab10 (1-181)", in: app)
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(protocolRow)
        tapToolbarAction(identifier: "protocolDictationTermsButton", label: "Dictation Terms", in: app)
        addDictationTerm("SDS-PAGE", spokenForm: "s d s page", scope: "protocol", in: app)
        captureScreenshot(lineup: "steps-macos", name: "dictation-03-protocol-terms", caption: "Dictation Terms on a protocol are used in every session of that protocol.", in: app)
        waitUntilHittableAndTap(app.buttons["dictationTermsDoneButton"])

        openTab("Sessions", in: app)
        let sessionCell = app.outlines["Sessions"].cells.containing(NSPredicate(
            format: "identifier == %@ AND value CONTAINS %@", "sessionRow", "Expression and purification of Rab10"
        )).firstMatch
        XCTAssertTrue(sessionCell.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionCell)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))
        let addAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        scrollDetailDown(untilVisible: addAnnotationButton, in: app)
        waitUntilHittableAndTap(addAnnotationButton)
        recordQueuedDictationNote(translate: true, captureRecordSheet: true, in: app)
        scrollDetailDown(untilVisible: addAnnotationButton, in: app)
        waitUntilHittableAndTap(addAnnotationButton)
        recordQueuedDictationNote(translate: false, captureRecordSheet: false, in: app)

        let status = app.staticTexts["deviceTranscriptionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        let stepText = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", "Using a 200", "Using a 200")).firstMatch
        scrollDetailUp(untilVisible: status, in: app)
        scrollDetailUp(untilVisible: stepText, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "dictation-05-queued", caption: "Both notes are saved. Each one shows its place in the on-device transcription queue, with Cancel.", in: app)

        let drained = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [drained], timeout: 300), .completed)
        let transcribed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "surnageant", "surnageant"))
        XCTAssertTrue(transcribed.firstMatch.waitForExistence(timeout: 20))
        scrollDetailUp(untilVisible: stepText, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "dictation-06-transcribed", caption: "The transcripts fill in on their own, with the English translation under the note that asked for it.", in: app)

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

        let settingsWindow = chooseWhisperKitBaseModel(in: app)
        settingsWindow.typeKey("w", modifierFlags: .command)

        openTab("Sessions", in: app)
        let sessionCell = app.outlines["Sessions"].cells.containing(NSPredicate(
            format: "identifier == %@ AND value CONTAINS %@", "sessionRow", "Expression and purification of Rab10"
        )).firstMatch
        XCTAssertTrue(sessionCell.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionCell)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))
        let notesMode = app.radioGroups["sessionModePicker"].radioButtons["Notes"]
        XCTAssertTrue(notesMode.waitForExistence(timeout: 10))
        notesMode.click()
        let addSessionAnnotation = app.buttons["addSessionAnnotationButton"]
        XCTAssertTrue(addSessionAnnotation.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(addSessionAnnotation)
        recordQueuedDictationNote(translate: false, captureRecordSheet: false, in: app)

        let status = app.staticTexts["deviceTranscriptionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "session-annotations-01-queued", caption: "A session audio note in Notes mode, saved straight away and waiting in the on-device transcription queue.", in: app)

        let drained = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [drained], timeout: 300), .completed)
        let transcribed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "surnageant", "surnageant"))
        XCTAssertTrue(transcribed.firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "session-annotations-02-transcribed", caption: "The transcript fills in under the session audio note when the device finishes.", in: app)

        let synced = try await fixture.waitForTranscribedSessionNote(containing: "surnageant")
        XCTAssertTrue(synced, "The session audio note should reach the server with its on-device transcript")
    }

    @MainActor
    private func chooseWhisperKitBaseModel(in app: XCUIApplication) -> XCUIElement {
        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] %@ OR title CONTAINS[c] %@", "settings", "Settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        let transcriptionRow = firstExisting(
            settingsWindow.buttons["settingsSidebarItem_transcription"],
            settingsWindow.staticTexts["Transcription"],
            app.staticTexts["Transcription"]
        )
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        let enginePicker = settingsWindow.radioGroups["transcriptionEnginePicker"]
        XCTAssertTrue(enginePicker.waitForExistence(timeout: 10))
        let whisperKitOption = enginePicker.radioButtons["WhisperKit"]
        XCTAssertTrue(whisperKitOption.waitForExistence(timeout: 5))
        whisperKitOption.click()
        let downloadBase = settingsWindow.buttons["downloadWhisperModelButton_openai_whisper-base"]
        let deleteBase = settingsWindow.buttons["deleteWhisperModelButton_openai_whisper-base"]
        XCTAssertTrue(downloadBase.waitForExistence(timeout: 30) || deleteBase.exists)
        if !deleteBase.exists {
            let settingsAnchor = settingsWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
            for _ in 0..<8 where !downloadBase.isHittable || !settingsWindow.frame.contains(downloadBase.frame) {
                settingsAnchor.scroll(byDeltaX: 0, deltaY: -200)
                Thread.sleep(forTimeInterval: 0.3)
            }
            waitUntilHittableAndTap(downloadBase)
            XCTAssertTrue(deleteBase.waitForExistence(timeout: 300))
        }
        let selectBase = settingsWindow.buttons["selectWhisperModelButton_openai_whisper-base"]
        if selectBase.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(selectBase)
        }
        return settingsWindow
    }

    @MainActor
    func testCaptureStandaloneSDRFMacOSManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let openSdrfButton = app.buttons["openLocalSdrfEditorButton"].firstMatch
        XCTAssertTrue(openSdrfButton.waitForExistence(timeout: 15))
        openSdrfButton.click()

        let browserWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "local-sdrf-browser", "SDRF Metadata Editor")).firstMatch
        XCTAssertTrue(browserWindow.waitForExistence(timeout: 10))
        let newTemplateButton = browserWindow.buttons["newLocalSdrfFromTemplateButton"].firstMatch
        XCTAssertTrue(newTemplateButton.waitForExistence(timeout: 10))
        newTemplateButton.click()
        let createButton = app.buttons["confirmCreateTemplateSdrfButton"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-02-template",
            caption: "Choose from bundled sdrf-pipelines templates and set the sample count offline.",
            window: browserWindow,
            in: app
        )

        createButton.click()
        let editorWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title CONTAINS %@", "local-sdrf-editor", "SDRF")).firstMatch
        XCTAssertTrue(editorWindow.waitForExistence(timeout: 12))
        let filterField = editorWindow.textFields["metadataTableColumnFilterField"].firstMatch
        XCTAssertTrue(filterField.waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-03-editor",
            caption: "Standalone SDRF documents open in the full Grid and Grouped editor with offline validation, TSV export, and Attach to Job.",
            window: editorWindow,
            in: app
        )

        editorWindow.typeKey("w", modifierFlags: .command)
        let docRow = browserWindow.descendants(matching: .any).matching(identifier: "localSdrfDocRow_New SDRF Table").firstMatch
        XCTAssertTrue(docRow.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-01-browser",
            caption: "The standalone SDRF Metadata Editor opens in its own window without signing in. Start from bundled templates or open a local SDRF file, and your local files are listed with their attach status.",
            window: browserWindow,
            in: app
        )
    }

    @MainActor
    func testCaptureLocalSDRFAttachMacOSManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-hold-sdrf-attach"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)
        openTab("Jobs", in: app)
        tapToolbarAction(identifier: "localSdrfFilesButton", label: "Local SDRF Files", in: app)

        let browserWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "local-sdrf-browser", "SDRF Metadata Editor")).firstMatch
        XCTAssertTrue(browserWindow.waitForExistence(timeout: 10))
        let newTemplateButton = browserWindow.buttons["newLocalSdrfFromTemplateButton"].firstMatch
        XCTAssertTrue(newTemplateButton.waitForExistence(timeout: 10))
        newTemplateButton.click()
        let createButton = app.buttons["confirmCreateTemplateSdrfButton"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 10))
        createButton.click()

        let editorWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@", "local-sdrf-editor")).firstMatch
        XCTAssertTrue(editorWindow.waitForExistence(timeout: 12))
        let attachButton = editorWindow.buttons["attachSdrfToJobButton"].firstMatch
        XCTAssertTrue(attachButton.waitForExistence(timeout: 12))
        attachButton.click()

        let jobRow = editorWindow.descendants(matching: .any).matching(identifier: "attachTargetJobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-04-attach-sheet",
            caption: "Attach to Job lists your cached jobs and can create a new one. A warning icon marks jobs that already have a metadata table.",
            window: editorWindow,
            in: app
        )

        jobRow.click()
        let replaceButton = editorWindow.descendants(matching: .any).matching(identifier: "confirmReplaceJobMetadataButton").firstMatch
        XCTAssertTrue(replaceButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-05-replace-prompt",
            caption: "Cupcake always asks before replacing a job's existing metadata table.",
            window: editorWindow,
            in: app
        )

        replaceButton.click()
        let waitingBanner = editorWindow.descendants(matching: .any).matching(identifier: "localSdrfAttachmentStatusBanner").firstMatch
        XCTAssertTrue(waitingBanner.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-06-waiting",
            caption: "Until the upload runs, the file shows Waiting to attach and keeps working as a normal editable copy.",
            window: editorWindow,
            in: app
        )

        editorWindow.typeKey("w", modifierFlags: .command)
        browserWindow.typeKey("w", modifierFlags: .command)

        let mainJobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(mainJobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(mainJobRow)
        let pendingEditorButton = app.buttons["openPendingLocalSdrfEditorButton"].firstMatch
        XCTAssertTrue(pendingEditorButton.waitForExistence(timeout: 15))
        scrollDetailDown(clearOfBottomBar: pendingEditorButton, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "local-sdrf-07-pending-job",
            caption: "While the upload is queued, the job shows the local file as its pending table and opens it in the editor.",
            in: app
        )
    }

    @MainActor
    func testCaptureMetadataEditorMacOSManualSteps() throws {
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
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 15))
        scrollDetailDown(clearOfBottomBar: openEditorButton, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-macos",
            name: "metadata-editor-01-summary",
            caption: "The job detail shows a metadata summary card with table name, sample count, column count, required empty cells, staff-only columns, and Open Editor.",
            in: app
        )

        waitUntilHittableAndTap(openEditorButton)
        let tableWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-table-detail", "Metadata Table")).firstMatch
        XCTAssertTrue(tableWindow.waitForExistence(timeout: 15))

        let gridSegment = firstExisting(
            tableWindow.radioGroups["metadataTableViewModePicker"].radioButtons["Grid"],
            tableWindow.buttons["Grid"]
        )
        if gridSegment.waitForExistence(timeout: 5) {
            gridSegment.click()
        }
        let sampleHeader = tableWindow.staticTexts["metadataGridSampleColumnHeader"].firstMatch
        XCTAssertTrue(sampleHeader.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "metadata-editor-02-grid",
            caption: "The Metadata Table window in Grid layout with a frozen sample column, pinned headers, spreadsheet tools, and Edit menu shortcuts.",
            window: tableWindow,
            in: app
        )

        let groupedSegment = firstExisting(
            tableWindow.radioGroups["metadataTableViewModePicker"].radioButtons["Grouped"],
            tableWindow.buttons["Grouped"]
        )
        XCTAssertTrue(groupedSegment.waitForExistence(timeout: 5))
        groupedSegment.click()
        XCTAssertTrue(tableWindow.descendants(matching: .any).matching(identifier: "metadataTableListRow_source name").firstMatch.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "metadata-editor-03-grouped",
            caption: "Grouped layout organizes each column by its distinct values while keeping the same filters, tools, and value editor.",
            window: tableWindow,
            in: app
        )

        gridSegment.click()
        XCTAssertTrue(sampleHeader.waitForExistence(timeout: 10))

        let columnFilter = tableWindow.textFields["metadataTableColumnFilterField"].firstMatch
        XCTAssertTrue(columnFilter.waitForExistence(timeout: 8))
        columnFilter.click()
        columnFilter.typeKey("a", modifierFlags: .command)
        columnFilter.typeText("replicate")
        Thread.sleep(forTimeInterval: 0.4)

        let pasteButton = tableWindow.buttons["pasteTSVButton"].firstMatch
        XCTAssertTrue(pasteButton.waitForExistence(timeout: 8))
        pasteButton.click()
        let pasteField = firstExisting(tableWindow.textViews["tsvPasteInputField"], tableWindow.textFields["tsvPasteInputField"])
        XCTAssertTrue(pasteField.waitForExistence(timeout: 8))
        pasteField.click()
        pasteField.typeKey("a", modifierFlags: .command)
        pasteField.typeKey(.delete, modifierFlags: [])
        pasteField.typeText("1\n2\nthree")
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "metadata-editor-04-paste-preview",
            caption: "Paste TSV previews parsed cells from Excel or another spreadsheet and flags ontology or validator errors before applying.",
            window: tableWindow,
            in: app
        )
        let cancelPaste = tableWindow.sheets.buttons["Cancel"].firstMatch
        if cancelPaste.waitForExistence(timeout: 3) {
            cancelPaste.click()
        } else {
            app.typeKey(.escape, modifierFlags: [])
        }
        Thread.sleep(forTimeInterval: 0.4)
        columnFilter.click()
        columnFilter.typeKey("a", modifierFlags: .command)
        columnFilter.typeKey(.delete, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.4)

        let findReplaceButton = tableWindow.buttons["tableFindReplaceButton"].firstMatch
        XCTAssertTrue(findReplaceButton.waitForExistence(timeout: 8))
        findReplaceButton.click()
        let wholeTableSegment = firstExisting(
            tableWindow.radioGroups["findReplaceScopePicker"].radioButtons["Whole Table"],
            tableWindow.buttons["Whole Table"]
        )
        if wholeTableSegment.waitForExistence(timeout: 3) {
            wholeTableSegment.click()
        }
        let findField = tableWindow.textFields["tableFindTextField"].firstMatch
        XCTAssertTrue(findField.waitForExistence(timeout: 8))
        findField.click()
        findField.typeText("homo sapiens")
        let replaceField = tableWindow.textFields["tableReplaceTextField"].firstMatch
        replaceField.click()
        replaceField.typeText("Homo sapiens")
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "metadata-editor-05-find-replace",
            caption: "Find & Replace previews every matching cell across the current column or whole table before applying changes.",
            window: tableWindow,
            in: app
        )
        let cancelFind = tableWindow.sheets.buttons["Cancel"].firstMatch
        if cancelFind.waitForExistence(timeout: 3) {
            cancelFind.click()
        } else {
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    @MainActor
    func testCaptureStaffColumnsMacOSManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        let windowMenu = app.menuBars.menuBarItems["Window"]
        windowMenu.click()
        let templatesItem = windowMenu.menuItems["Metadata Table Templates"]
        XCTAssertTrue(templatesItem.waitForExistence(timeout: 5))
        templatesItem.click()
        let templatesWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "table-template-manager", "Metadata Table Templates")).firstMatch
        XCTAssertTrue(templatesWindow.waitForExistence(timeout: 10))

        let templateRow = templatesWindow.descendants(matching: .any).matching(identifier: "myTableTemplateRow_HEp-3 dormancy template").firstMatch
        XCTAssertTrue(templateRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(templateRow)
        let editButton = templatesWindow.descendants(matching: .any).matching(identifier: "editTableTemplateButton").firstMatch
        XCTAssertTrue(editButton.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(editButton)

        let selectButton = templatesWindow.descendants(matching: .any).matching(identifier: "templateColumnSelectModeButton").firstMatch
        XCTAssertTrue(selectButton.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(selectButton)

        let staffColumns = ["comment[instrument]", "comment[dissociation method]", "comment[collision energy]", "comment[precursor mass tolerance]", "comment[fragment mass tolerance]"]
        let scrollAnchor = templatesWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        for name in staffColumns {
            let row = templatesWindow.descendants(matching: .any).matching(identifier: "templateColumnRow_\(name)").firstMatch
            for _ in 0..<60 {
                if row.exists, row.isHittable, templatesWindow.frame.insetBy(dx: 0, dy: 80).contains(row.frame) { break }
                scrollAnchor.scroll(byDeltaX: 0, deltaY: -100)
                Thread.sleep(forTimeInterval: 0.3)
            }
            XCTAssertTrue(row.isHittable, name)
            waitUntilHittableAndTap(row)
        }
        let staffOnlyButton = templatesWindow.descendants(matching: .any).matching(identifier: "templateColumnBulkStaffOnlyButton").firstMatch
        XCTAssertTrue(staffOnlyButton.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-macos",
            name: "staff-columns-01-template-select",
            caption: "In the template editor, Select turns on multi-select. Pick the columns core staff fill in, such as the instrument settings.",
            window: templatesWindow,
            in: app
        )

        for _ in 0..<60 {
            if staffOnlyButton.isHittable, templatesWindow.frame.insetBy(dx: 0, dy: 80).contains(staffOnlyButton.frame) { break }
            scrollAnchor.scroll(byDeltaX: 0, deltaY: 100)
            Thread.sleep(forTimeInterval: 0.3)
        }
        waitUntilHittableAndTap(staffOnlyButton)
        Thread.sleep(forTimeInterval: 2.0)
        waitUntilHittableAndTap(selectButton)
        let firstStaffRow = templatesWindow.descendants(matching: .any).matching(identifier: "templateColumnRow_comment[instrument]").firstMatch
        for _ in 0..<60 {
            if firstStaffRow.isHittable, templatesWindow.frame.insetBy(dx: 0, dy: 80).contains(firstStaffRow.frame) { break }
            scrollAnchor.scroll(byDeltaX: 0, deltaY: -100)
            Thread.sleep(forTimeInterval: 0.3)
        }
        scrollAnchor.scroll(byDeltaX: 0, deltaY: -150)
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "staff-columns-02-template-marked",
            caption: "Staff Only marks the selected columns with an orange shield. Tables created from this template copy the setting.",
            window: templatesWindow,
            in: app
        )
        templatesWindow.typeKey(.escape, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.4)
        templatesWindow.typeKey("w", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.6)

        captureStaffColumnsJob(lineup: "steps-macos", asStaff: true, in: app)

        signOutViaSettings(in: app)
        signIn(app, username: "submitter", password: "submitter123")
        waitForSignInSyncToFinish(in: app)
        captureStaffColumnsJob(lineup: "steps-macos", asStaff: false, in: app)
    }

    @MainActor
    private func signOutViaSettings(in app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] %@ OR title CONTAINS[c] %@", "settings", "Settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        let accountRow = firstExisting(
            settingsWindow.buttons["settingsSidebarItem_account"],
            settingsWindow.staticTexts["Account"]
        )
        XCTAssertTrue(accountRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(accountRow)
        let signOutButton = settingsWindow.buttons["signOutButton"].firstMatch
        XCTAssertTrue(signOutButton.waitForExistence(timeout: 10))
        let anchor = settingsWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        for _ in 0..<15 {
            if signOutButton.isHittable, settingsWindow.frame.contains(signOutButton.frame) { break }
            anchor.scroll(byDeltaX: 0, deltaY: -200)
            Thread.sleep(forTimeInterval: 0.3)
        }
        waitUntilHittableAndTap(signOutButton)
        Thread.sleep(forTimeInterval: 1.0)
        if settingsWindow.exists {
            settingsWindow.typeKey("w", modifierFlags: .command)
        }
        XCTAssertTrue(app.textFields["serverURLField"].waitForExistence(timeout: 15))
    }

    @MainActor
    private func captureStaffColumnsJob(lineup: String, asStaff: Bool, in app: XCUIApplication) {
        openTab("Jobs", in: app)
        if asStaff {
            let assignedSegment = firstExisting(
                app.radioGroups["jobModeFilterPicker"].radioButtons["Assigned"],
                app.buttons["Assigned"]
            )
            XCTAssertTrue(assignedSegment.waitForExistence(timeout: 10))
            assignedSegment.click()
        }
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 follow-up").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 20))
        waitUntilHittableAndTap(jobRow)
        let openEditorButton = app.buttons["openMetadataEditorButton"].firstMatch
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 15))
        scrollDetailDown(clearOfBottomBar: openEditorButton, in: app)
        Thread.sleep(forTimeInterval: 0.4)
        if !asStaff {
            captureScreenshot(
                lineup: lineup,
                name: "staff-columns-03-summary",
                caption: "The submitter's job summary counts the staff-only columns that came from the template.",
                in: app
            )
        }
        waitUntilHittableAndTap(openEditorButton)
        let tableWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-table-detail", "Metadata Table")).firstMatch
        XCTAssertTrue(tableWindow.waitForExistence(timeout: 15))
        let gridSegment = firstExisting(
            tableWindow.radioGroups["metadataTableViewModePicker"].radioButtons["Grid"],
            tableWindow.buttons["Grid"]
        )
        if gridSegment.waitForExistence(timeout: 5) {
            gridSegment.click()
        }
        XCTAssertTrue(tableWindow.staticTexts["metadataGridSampleColumnHeader"].firstMatch.waitForExistence(timeout: 15))
        let staffSegment = firstExisting(
            tableWindow.radioGroups["staffOnlyFilterPicker"].radioButtons["Staff"],
            tableWindow.buttons["Staff"]
        )
        XCTAssertTrue(staffSegment.waitForExistence(timeout: 10))
        staffSegment.click()
        Thread.sleep(forTimeInterval: 0.8)
        captureScreenshot(
            lineup: lineup,
            name: asStaff ? "staff-columns-05-staff-view" : "staff-columns-04-submitter-view",
            caption: asStaff
                ? "Assigned core staff can fill in the staff-only columns. The Show picker switches between all, user, and staff columns."
                : "The submitter sees the staff-only columns but cannot edit them. Every other column stays editable.",
            window: tableWindow,
            in: app
        )
        if asStaff {
            captureImportScopeAndExportMenus(lineup: lineup, tableWindow: tableWindow, in: app)
        }
        tableWindow.typeKey("w", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.6)
    }

    @MainActor
    private func captureImportScopeAndExportMenus(lineup: String, tableWindow: XCUIElement, in app: XCUIApplication) {
        let importMenu = tableWindow.descendants(matching: .any).matching(identifier: "importMenu").firstMatch
        XCTAssertTrue(importMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(importMenu)
        let scopeItem = firstExisting(app.menuItems["importScopePicker"], app.menuItems["Columns to Import"])
        XCTAssertTrue(scopeItem.waitForExistence(timeout: 5))
        scopeItem.hover()
        Thread.sleep(forTimeInterval: 0.8)
        captureScreenshot(
            lineup: lineup,
            name: "staff-columns-06-import-scope",
            caption: "Core staff choose under Columns to Import whether an import fills all columns or only the submitter columns.",
            window: tableWindow,
            includingOpenMenus: true,
            in: app
        )
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.4)

        let exportMenu = tableWindow.descendants(matching: .any).matching(identifier: "exportMenu").firstMatch
        XCTAssertTrue(exportMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(exportMenu)
        let annotationToggle = firstExisting(app.menuItems["includeAnnotationToolToggle"], app.menuItems["Name Cupcake in the SDRF"])
        XCTAssertTrue(annotationToggle.waitForExistence(timeout: 5))
        annotationToggle.click()
        Thread.sleep(forTimeInterval: 0.4)
        waitUntilHittableAndTap(exportMenu)
        XCTAssertTrue(annotationToggle.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: lineup,
            name: "job-08-export-menu",
            caption: "Exporting the metadata table as an SDRF file or Excel spreadsheet, with the app named in the SDRF file.",
            window: tableWindow,
            includingOpenMenus: true,
            in: app
        )
        app.typeKey(.escape, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.4)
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
        let settingsWindow = chooseWhisperKitBaseModel(in: app)
        settingsWindow.typeKey("w", modifierFlags: .command)

        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_\(jobName)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)

        let addNote = app.buttons["addJobNoteButton"]
        XCTAssertTrue(addNote.waitForExistence(timeout: 15))
        scrollDetailDown(clearOfBottomBar: addNote, in: app)
        let rolePicker = firstExisting(app.popUpButtons["jobNotePostingRolePicker"], app.buttons["jobNotePostingRolePicker"])
        XCTAssertTrue(rolePicker.waitForExistence(timeout: 5))
        selectPickerOption(identifier: "jobNotePostingRolePicker", option: "Requester", in: app)
        let emptyNotes = app.staticTexts["jobNotesEmpty"]
        scrollDetailDown(clearOfBottomBar: addNote, in: app)
        XCTAssertTrue(emptyNotes.waitForExistence(timeout: 5))
        XCTAssertEqual(rolePicker.value as? String, "Requester")
        captureScreenshot(lineup: "steps-macos", name: "job-notes-01-empty", caption: "Notes at the bottom of a job. Someone who is both the requester and assigned staff chooses which one they post as.", in: app)

        waitUntilHittableAndTap(addNote)
        let textKind = app.buttons["annotationKind_text"]
        XCTAssertTrue(textKind.waitForExistence(timeout: 8))
        captureScreenshot(lineup: "steps-macos", name: "job-notes-02-add", caption: "Add Note offers text, photos, video, sketches and audio recordings.", window: app.sheets.firstMatch, in: app)
        waitUntilHittableAndTap(textKind)
        let noteField = app.textFields["noteTextField"]
        XCTAssertTrue(noteField.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(noteField)
        noteField.typeText("Samples are in the -80 freezer, rack B. Please run them with the 60 min gradient.")
        waitUntilHittableAndTap(app.buttons["saveNoteButton"])
        XCTAssertTrue(waitForTextAppearing("rack B", in: app, timeout: 15))

        scrollDetailDown(clearOfBottomBar: addNote, in: app)
        selectPickerOption(identifier: "jobNotePostingRolePicker", option: "Core Staff", in: app)
        scrollDetailDown(clearOfBottomBar: addNote, in: app)
        XCTAssertEqual(rolePicker.value as? String, "Core Staff")
        waitUntilHittableAndTap(addNote)
        recordQueuedDictationNote(translate: false, captureRecordSheet: false, in: app)

        let status = app.staticTexts["deviceTranscriptionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        let drained = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [drained], timeout: 300), .completed)
        let transcribed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "surnageant", "surnageant"))
        XCTAssertTrue(transcribed.firstMatch.waitForExistence(timeout: 20))
        scrollDetailDown(clearOfBottomBar: addNote, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "job-notes-03-notes", caption: "The requester's note and the core staff recording, with its on-device transcript.", in: app)

        let saved = try await fixture.notes(jobID: jobID)
        XCTAssertEqual(saved.compactMap { $0["role"] as? String }.sorted(), ["staff", "user"])
        let recording = try await fixture.waitForTranscribedNote(jobID: jobID, containing: "surnageant")
        XCTAssertEqual(recording?["role"] as? String, "staff")
        XCTAssertEqual(recording?["annotation_user"] as? String, "testuser")
    }

    @MainActor
    private func recordQueuedDictationNote(translate: Bool, captureRecordSheet: Bool, in app: XCUIApplication) {
        let audioKind = app.buttons["annotationKind_audio"]
        XCTAssertTrue(audioKind.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(audioKind)
        let startRecording = app.buttons["startRecordingButton"]
        XCTAssertTrue(startRecording.waitForExistence(timeout: 10))
        selectPickerOption(identifier: "spokenLanguagePicker", option: "French (France)", in: app)
        waitUntilHittableAndTap(startRecording)
        let recordingWindow = app.sheets.firstMatch
        XCTAssertTrue(recordingWindow.staticTexts["recordingReadyNote"].waitForExistence(timeout: 10))
        let translateToggle = recordingWindow.descendants(matching: .any)["translateToEnglishToggle"].firstMatch
        if translate, translateToggle.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(translateToggle)
        }
        if captureRecordSheet {
            Thread.sleep(forTimeInterval: 0.5)
            captureScreenshot(lineup: "steps-macos", name: "dictation-04-record", caption: "Record Audio Note with Also translate to English switched on. Save closes the sheet straight away.", window: recordingWindow, in: app)
        }
        let save = recordingWindow.buttons["saveMediaAnnotationButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(save)
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed)
    }

    @MainActor
    private func addDictationTerm(_ text: String, spokenForm: String?, scope: String, window: XCUIElement? = nil, in app: XCUIApplication) {
        let root = window ?? app
        let termField = root.textFields["newDictationTermField_\(scope)"]
        XCTAssertTrue(termField.waitForExistence(timeout: 10))
        let scrollWindow = window ?? app.windows.firstMatch
        let anchor = scrollWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<12 where !termField.isHittable || !scrollWindow.frame.contains(termField.frame) {
            anchor.scroll(byDeltaX: 0, deltaY: -280)
            Thread.sleep(forTimeInterval: 0.3)
        }
        waitUntilHittableAndTap(termField)
        termField.typeText(text)
        if let spokenForm {
            let spokenField = root.textFields["newDictationSpokenFormField_\(scope)"]
            waitUntilHittableAndTap(spokenField)
            spokenField.typeText(spokenForm)
        }
        waitUntilHittableAndTap(root.buttons["addDictationTermButton_\(scope)"])
        let removeButton = root.buttons["removeDictationTermButton_\(text)"]
        XCTAssertTrue(removeButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)
    }

    @MainActor
    func testCaptureProjectHistoryManualSteps() async throws {
        let fixture = ManualProjectHistoryFixture(baseURL: baseURL, jobName: "HEp-3 dormancy metadata review")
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
        XCTAssertTrue(waitForTextAppearing(fixture.projectName, in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "job-project-assignment", caption: "The job belongs to the same project as the session.", in: app)

        let openEditor = app.buttons["openMetadataEditorButton"]
        scrollDetailDown(untilVisible: openEditor, in: app)
        XCTAssertTrue(openEditor.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(openEditor)

        let tableWindow = app.windows.matching(NSPredicate(
            format: "identifier CONTAINS %@ OR title == %@", "metadata-table-detail", "Metadata Table"
        )).firstMatch
        XCTAssertTrue(tableWindow.waitForExistence(timeout: 10))
        let groupedSegment = tableWindow.radioGroups["metadataTableViewModePicker"].radioButtons["Grouped"]
        if groupedSegment.waitForExistence(timeout: 5) {
            groupedSegment.click()
        }
        let column = tableWindow.buttons["metadataTableListRow_\(fixture.columnName)"]
        XCTAssertTrue(column.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(column)

        let editor = app.windows.matching(NSPredicate(
            format: "identifier CONTAINS %@ OR title == %@", "metadata-value-editor", "Edit Value"
        )).firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let suggestion = editor.buttons["projectSessionAnnotationValue_\(fixture.suggestedValue)"]
        let anchor = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.62))
        for _ in 0..<8 where !suggestion.isHittable || !editor.frame.contains(suggestion.frame) {
            anchor.scroll(byDeltaX: 0, deltaY: -180)
        }
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        XCTAssertTrue(editor.frame.contains(suggestion.frame))
        captureScreenshot(lineup: "steps-macos", name: "job-project-suggestions", caption: "Project Session Annotations offers the organism value from the session.", window: editor, in: app)
        waitUntilHittableAndTap(suggestion)

        tapToolbarAction(identifier: "saveMetadataValueButton", label: "Save", window: editor, in: app)
        XCTAssertTrue(waitForTextAppearing(fixture.suggestedValue, in: app, timeout: 10))
        let savedValue = try await fixture.savedValue()
        XCTAssertEqual(savedValue, fixture.suggestedValue)
        captureScreenshot(lineup: "steps-macos", name: "job-project-suggestion-saved", caption: "The job metadata shows the organism value after saving.", window: tableWindow, in: app)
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
            lineup: "steps-macos",
            name: "backup-01-restored-banner",
            caption: "A restored offline notebook opens isolated with a banner confirming nothing is sent to a server.",
            in: app
        )

        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@", "settings-AppWindow")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        let backupItem = firstExisting(
            settingsWindow.staticTexts["settingsSidebarItem_backup"],
            settingsWindow.buttons["settingsSidebarItem_backup"],
            settingsWindow.cells["settingsSidebarItem_backup"],
            settingsWindow.staticTexts["Backup & Restore"]
        )
        XCTAssertTrue(backupItem.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(backupItem)
        let reconcileButton = settingsWindow.buttons["reconcileRestoredNotebookButton"]
        XCTAssertTrue(reconcileButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "backup-02-settings",
            caption: "Settings > Backup & Restore shows active restored metadata, excluded attachments, paused changes, export, and recovery controls.",
            window: settingsWindow,
            in: app
        )

        waitUntilHittableAndTap(reconcileButton)
        let reconcileSheet = settingsWindow.sheets.firstMatch
        XCTAssertTrue(reconcileSheet.waitForExistence(timeout: 10))
        XCTAssertTrue(reconcileSheet.buttons["applyReconciliationButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "backup-05-reconcile-sheet",
            caption: "Reconnect & Reconcile checks server identity and lets you review, opt in, or discard each paused operation.",
            window: settingsWindow,
            in: app
        )
        waitUntilHittableAndTap(reconcileSheet.buttons["Cancel"])
        Thread.sleep(forTimeInterval: 0.4)

        let exportButton = settingsWindow.buttons["exportBackupButton"]
        let scrollAnchor = settingsWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<8 where !exportButton.isHittable || !settingsWindow.frame.contains(exportButton.frame) {
            scrollAnchor.scroll(byDeltaX: 0, deltaY: -220)
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(exportButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(exportButton)
        let exportSheet = settingsWindow.sheets.firstMatch
        XCTAssertTrue(exportSheet.waitForExistence(timeout: 10))
        XCTAssertTrue(exportSheet.buttons["beginExportBackupButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "backup-03-export-sheet",
            caption: "Export Encrypted Backup asks for a passphrase and verifies decryption and SHA-256 hashes before saving off-device.",
            window: settingsWindow,
            in: app
        )
        waitUntilHittableAndTap(exportSheet.buttons["Cancel"])
        Thread.sleep(forTimeInterval: 0.4)

        let restoreButton = settingsWindow.buttons["restoreBackupButton"]
        for _ in 0..<8 where !restoreButton.isHittable || !settingsWindow.frame.contains(restoreButton.frame) {
            scrollAnchor.scroll(byDeltaX: 0, deltaY: -220)
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(restoreButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(restoreButton)
        let restoreSheet = settingsWindow.sheets.firstMatch
        XCTAssertTrue(restoreSheet.waitForExistence(timeout: 10))
        XCTAssertTrue(restoreSheet.buttons["confirmRestoreBackupButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "backup-04-restore-sheet",
            caption: "Restore Encrypted Backup opens a .cupcakebackup file as a separate offline notebook without touching existing data.",
            window: settingsWindow,
            in: app
        )
        waitUntilHittableAndTap(restoreSheet.buttons["Cancel"])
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
        let instrumentBadge = app.buttons["jobInstrumentMissing"]
        XCTAssertTrue(instrumentBadge.waitForExistence(timeout: 10))
        XCTAssertEqual(instrumentBadge.label, "Retired Q Exactive · Missing")
        let projectBadge = app.buttons.matching(identifier: "missingResourceBadge").firstMatch
        XCTAssertTrue(projectBadge.exists)
        XCTAssertEqual(projectBadge.label, "Archived Proteomics Study · Missing")
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "missing-record-badge",
            caption: "A deleted project and instrument keep their names with a Missing badge. Click the badge to see why.",
            in: app
        )
    }

    @MainActor
    func testCaptureNotebookView() throws {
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
        captureScreenshot(lineup: "steps-macos", name: "rab10-protocol-section", caption: "The Overnight culture section of the Rab10 protocol.", in: app)
        waitUntilHittableAndTap(firstStep)
        XCTAssertTrue(waitForTextAppearing("LB broth medium", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "rab10-protocol-step", caption: "The step details show the resolved templates and the linked reagent.", in: app)
        openTab("Sessions", in: app)

        let session = findStaticText(containing: "Rab10 Expression and Purification", in: app)
        XCTAssertTrue(session.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(session)

        let mode = app.radioGroups["sessionModePicker"]
        if mode.exists {
            tapToolbarAction(identifier: "toggleSessionNotebookButton", label: "Notebook View", in: app)
        }
        XCTAssertTrue(mode.waitForNonExistence(timeout: 5))
        let add = app.buttons.matching(identifier: "addStepAnnotationButton").firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        for identifier in ["notebookSectionHeading", "notebookStepHeading", "notebookAnnotationsHeading"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: identifier).firstMatch.waitForExistence(timeout: 5))
        }
        captureScreenshot(lineup: "steps-macos", name: "rab10-notebook", caption: "Notebook View shows the protocol and step annotations together.", in: app)

        scrollDetailDown(untilVisible: add, in: app)
        waitUntilHittableAndTap(add)
        XCTAssertTrue(app.buttons["annotationKind_text"].waitForExistence(timeout: 8))
        let destination = app.descendants(matching: .any).matching(identifier: "annotationDestination").firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        XCTAssertTrue([destination.label, destination.value as? String ?? ""].joined(separator: " ").contains("Overnight culture"))
        let annotationWindow = app.windows.containing(.button, identifier: "annotationKind_text").firstMatch
        captureScreenshot(lineup: "steps-macos", name: "rab10-notebook-add", caption: "Add to Step opens the available annotation tools.", window: annotationWindow, in: app)
        app.typeKey(.escape, modifierFlags: [])

        tapToolbarAction(identifier: "toggleSessionNotebookButton", label: "Standard View", in: app)
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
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

        tapToolbarAction(identifier: "openBenchModeButton", label: "Bench Mode", in: app)
        let benchWindow = app.windows.matching(NSPredicate(format: "title CONTAINS %@", "Bench Mode")).firstMatch
        XCTAssertTrue(benchWindow.waitForExistence(timeout: 10))
        moveBenchToTimedStep(benchWindow, in: app)
        XCTAssertTrue(benchWindow.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)

        let verbosityMenu = firstExisting(benchWindow.menuButtons["benchVerbosityMenu"], benchWindow.buttons["benchVerbosityMenu"])
        XCTAssertTrue(verbosityMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(verbosityMenu)
        let slmMenuItem = firstExisting(
            app.menuItems["Free-Form SLM Narration (Experimental)"],
            app.menuItems.matching(NSPredicate(format: "title CONTAINS %@", "Free-Form SLM")).firstMatch,
            app.buttons["benchMenuSLMToggle"]
        )
        XCTAssertTrue(slmMenuItem.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-04-controls-menu",
            caption: "Switch audio feedback verbosity, toggle on-device wake word, enable experimental SLM narration, or open Scan Stand directly from the Bench Mode window toolbar.",
            window: benchWindow,
            in: app
        )

        slmMenuItem.click()
        Thread.sleep(forTimeInterval: 0.4)

        let commandField = benchWindow.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        let narration = "Used 60 mg/L of Kanamycin Monosulphate instead of 50, OD was 0.8, starting incubation at 37 degrees."
        replaceText(in: commandField, with: narration, in: app)
        waitUntilHittableAndTap(benchWindow.buttons["benchRunCommandButton"])

        let confirmButton = benchWindow.buttons["benchConfirmButton"]
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 15))
        benchWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.55)).scroll(byDeltaX: 0, deltaY: -160)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-10-slm-proposal",
            caption: "Experimental on-device SLM breaks free-form multi-clause narration into a reviewable checklist of reagent deductions, variations, notes, and timers with the verbatim transcript preserved.",
            window: benchWindow,
            in: app
        )

        if benchWindow.buttons["benchCancelButton"].waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(benchWindow.buttons["benchCancelButton"])
            Thread.sleep(forTimeInterval: 0.4)
        }
        waitUntilHittableAndTap(benchWindow.buttons["closeBenchModeButton"])
        Thread.sleep(forTimeInterval: 0.6)

        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] %@ OR title CONTAINS[c] %@", "settings", "Settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForTextAppearing("Appearance", in: app, timeout: 10))
        let targetWindow = settingsWindow
        let transcriptionRow = firstExisting(
            targetWindow.buttons["settingsSidebarItem_transcription"],
            targetWindow.staticTexts["Transcription"],
            app.staticTexts["Transcription"]
        )
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        let slmToggle = firstExisting(
            targetWindow.checkBoxes["enableBenchSLMToggle"],
            targetWindow.switches["enableBenchSLMToggle"],
            app.switches["enableBenchSLMToggle"],
            app.checkBoxes["enableBenchSLMToggle"]
        )
        scrollDetailDown(untilVisible: slmToggle, in: app)
        XCTAssertTrue(slmToggle.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-05-settings",
            caption: "Settings > Transcription configures the offline sherpa-onnx wake-word model, experimental on-device SLM narration, Bench Action QR Deck export, and custom vocabulary.",
            window: targetWindow,
            in: app
        )
    }

    @MainActor
    func testCaptureBenchBLEManualSteps() throws {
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

        tapToolbarAction(identifier: "openBenchModeButton", label: "Bench Mode", in: app)
        let benchWindow = app.windows.matching(NSPredicate(format: "title CONTAINS %@", "Bench Mode")).firstMatch
        XCTAssertTrue(benchWindow.waitForExistence(timeout: 10))
        moveBenchToTimedStep(benchWindow, in: app)
        XCTAssertTrue(benchWindow.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.4)

        let verbosityMenu = firstExisting(benchWindow.menuButtons["benchVerbosityMenu"], benchWindow.buttons["benchVerbosityMenu"])
        XCTAssertTrue(verbosityMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(verbosityMenu)
        let bleMenuItem = firstExisting(
            app.menuItems.matching(NSPredicate(format: "title CONTAINS %@", "BLE Lab Sensors")).firstMatch,
            app.buttons["benchMenuBLESensorsButton"]
        )
        XCTAssertTrue(bleMenuItem.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-04-controls-menu",
            caption: "Switch audio feedback verbosity, toggle wake word or experimental SLM narration, and open Scan Stand or BLE Lab Sensors directly from the Bench Mode window toolbar.",
            window: benchWindow,
            in: app
        )

        bleMenuItem.click()
        let logSnapshotButton = firstExisting(benchWindow.buttons["bleLogSnapshotButton"], app.buttons["bleLogSnapshotButton"])
        XCTAssertTrue(logSnapshotButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-11-ble-sensors",
            caption: "BLE Lab Sensors connects directly to standard Bluetooth SIG and serial UART lab instruments, displaying live stability-badged readings, snapshot logging, continuous stream recording, and CSV export.",
            window: benchWindow,
            in: app
        )

        waitUntilHittableAndTap(logSnapshotButton)
        Thread.sleep(forTimeInterval: 0.5)
        let doneButton = firstExisting(benchWindow.buttons["closeBLESensorSheetButton"], app.buttons["closeBLESensorSheetButton"])
        waitUntilHittableAndTap(doneButton)
        let quickLogButton = benchWindow.buttons["benchQuickLogBLEButton"]
        XCTAssertTrue(quickLogButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-12-ble-live-logged",
            caption: "Connected BLE instruments appear in Bench Mode's live status card with a one-click Log button, writing timestamped readings offline to the active step's notes and command audit trail.",
            window: benchWindow,
            in: app
        )
    }

    @MainActor
    func testCaptureScanStandAndQRManualSteps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openTab("Inventory", in: app)
        let freezerRow = app.descendants(matching: .any).matching(identifier: "storageLocationRow_Proteomics Freezer").firstMatch
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(freezerRow)
        Thread.sleep(forTimeInterval: 0.6)

        let reagentRow = app.descendants(matching: .any).matching(identifier: "storedReagentRow_Trypsin Gold (MS Grade)").firstMatch
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(reagentRow)

        let moreMenu = firstExisting(app.menuButtons["storedReagentMoreMenu"], app.buttons["storedReagentMoreMenu"])
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)

        let exportQRItem = firstExisting(app.menuItems["Print / Export QR Label"], app.buttons["exportStoredReagentQRButton"])
        XCTAssertTrue(exportQRItem.waitForExistence(timeout: 5))
        exportQRItem.click()

        let printButton = app.buttons["printQRLabelPDFButton"]
        XCTAssertTrue(printButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)

        var reagentQRPayload = "cupcake://action/next-step"
        for textElement in app.staticTexts.allElementsBoundByIndex {
            let value = textElement.value as? String ?? textElement.label
            if value.contains("reagentId=") || value.hasPrefix("cupcake://reagent/") {
                reagentQRPayload = value
                break
            }
        }

        captureScreenshot(
            lineup: "steps-macos",
            name: "storage-11-qr-label",
            caption: "Print or export QR labels for a stored reagent in Web Share URL or compact offline cupcake:// URI format, with selectable copies per US Letter sheet.",
            in: app
        )
        waitUntilHittableAndTap(app.buttons["closeQRLabelExportButton"])
        Thread.sleep(forTimeInterval: 0.4)

        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 10))

        tapToolbarAction(identifier: "openBenchModeButton", label: "Bench Mode", in: app)
        let benchWindow = app.windows.matching(NSPredicate(format: "title CONTAINS %@", "Bench Mode")).firstMatch
        XCTAssertTrue(benchWindow.waitForExistence(timeout: 10))
        moveBenchToTimedStep(benchWindow, in: app)

        let scanStandButton = benchWindow.buttons["benchScanStandButton"]
        XCTAssertTrue(scanStandButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(scanStandButton)

        let manualField = benchWindow.textFields["scanStandManualPayloadField"]
        XCTAssertTrue(manualField.waitForExistence(timeout: 10))
        replaceText(in: manualField, with: "cupcake://action/next-step", in: app)
        waitUntilHittableAndTap(benchWindow.buttons["scanStandManualSubmitButton"])
        Thread.sleep(forTimeInterval: 0.5)

        replaceText(in: manualField, with: reagentQRPayload, in: app)
        waitUntilHittableAndTap(benchWindow.buttons["scanStandManualSubmitButton"])
        XCTAssertTrue(benchWindow.buttons.matching(identifier: "benchConfirmButton").firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)

        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-08-scan-stand",
            caption: "Bench Scan Stand continuously reads reagent labels and Bench Action QR cards from built-in, USB, or Continuity cameras with a 2.5-second cooldown.",
            window: benchWindow,
            in: app
        )
        waitUntilHittableAndTap(benchWindow.buttons["closeScanStandButton"])
        Thread.sleep(forTimeInterval: 0.4)
        if benchWindow.buttons["benchCancelButton"].waitForExistence(timeout: 2) {
            waitUntilHittableAndTap(benchWindow.buttons["benchCancelButton"])
        }

        let verbosityMenu = firstExisting(benchWindow.menuButtons["benchVerbosityMenu"], benchWindow.buttons["benchVerbosityMenu"])
        XCTAssertTrue(verbosityMenu.waitForExistence(timeout: 8))
        waitUntilHittableAndTap(verbosityMenu)
        let qrDeckItem = firstExisting(app.menuItems["Print / Export Bench QR Deck"], app.buttons["benchMenuExportQRDeckButton"])
        XCTAssertTrue(qrDeckItem.waitForExistence(timeout: 5))
        qrDeckItem.click()

        XCTAssertTrue(benchWindow.buttons["printQRLabelPDFButton"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-09-qr-deck",
            caption: "Print or share the 8-card Bench Action QR Deck PDF for zero-battery, noise-immune control in Bench Scan Stand.",
            window: benchWindow,
            in: app
        )
        waitUntilHittableAndTap(benchWindow.buttons["closeQRLabelExportButton"])
    }

    @MainActor
    func testCaptureBenchOCRManualSteps() throws {
        let fixturesDir = "/Users/toanphung/iOSProject/Cupcake/Packages/CupcakeKit/Tests/CupcakeTranscriptionTests/Fixtures"
        let outDir = URL(fileURLWithPath: "/tmp/cupcake_ocr_shots_macos", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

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

        tapToolbarAction(identifier: "openBenchModeButton", label: "Bench Mode", in: app)
        let benchWindow = app.windows.matching(NSPredicate(format: "title CONTAINS %@", "Bench Mode")).firstMatch
        XCTAssertTrue(benchWindow.waitForExistence(timeout: 10))
        moveBenchToTimedStep(benchWindow, in: app)

        let commandField = benchWindow.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        replaceText(in: commandField, with: "Read pH", in: app)
        waitUntilHittableAndTap(benchWindow.buttons["benchRunCommandButton"])

        let readDisplayButton = benchWindow.buttons["benchOCRReadDisplayButton"]
        XCTAssertTrue(readDisplayButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        waitUntilHittableAndTap(readDisplayButton)

        let saveStaticButton = benchWindow.buttons["benchOCRSaveStaticButton"]
        XCTAssertTrue(saveStaticButton.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        let staticShot = benchWindow.screenshot()
        try? staticShot.pngRepresentation.write(to: outDir.appendingPathComponent("bench-06-ocr-static.png"))
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-06-ocr-static",
            caption: "Static Display OCR frames multiple readout regions (pH and Temp), parses numeric values and units on-device, and saves both the reading note and cropped proof image.",
            window: benchWindow,
            in: app
        )

        let streamSegment = benchWindow.radioButtons["Stream -> WebVTT"].exists
            ? benchWindow.radioButtons["Stream -> WebVTT"]
            : benchWindow.buttons["Stream -> WebVTT"]
        XCTAssertTrue(streamSegment.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(streamSegment)

        let analyzeButton = benchWindow.buttons["benchOCRAnalyzeVideoButton"]
        XCTAssertTrue(analyzeButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        waitUntilHittableAndTap(analyzeButton)

        let saveStreamButton = benchWindow.buttons["benchOCRSaveStreamButton"]
        XCTAssertTrue(saveStreamButton.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 0.5)
        let streamShot = benchWindow.screenshot()
        try? streamShot.pngRepresentation.write(to: outDir.appendingPathComponent("bench-07-ocr-stream.png"))
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-07-ocr-stream",
            caption: "Continuous Stream OCR records from built-in or external USB/Continuity cameras (or imported video), filters flicker, and saves synchronized WebVTT captions with CSV export.",
            window: benchWindow,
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
        tapToolbarAction(identifier: "metadataTablesBrowserButton", label: "Metadata Tables", in: app)
        let browser = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-tables-browser", "Metadata Tables")).firstMatch
        XCTAssertTrue(browser.waitForExistence(timeout: 10))
        let search = browser.textFields["metadataTablesBrowserSearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.click()
        search.typeText("SDRF tools\n")
        let row = browser.descendants(matching: .any).matching(identifier: "metadataTableRow_\(ManualAdminToolsFixture.tableName)").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(row)

        openTableTool("validateSDRFButton", label: "Validate SDRF…", window: browser, in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "validationSchema_ms-proteomics").firstMatch.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "table-tools-01-validate-setup",
            caption: "Validate SDRF: choose the schemas to check against and the checks to run.", window: browser, in: app
        )
        waitUntilHittableAndTap(app.buttons["runValidationButton"])
        let summary = app.descendants(matching: .any).matching(identifier: "validationSummary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 120))
        XCTAssertTrue(waitForTextAppearing("Needs attention", in: app, timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "table-tools-02-validate-report",
            caption: "The report lists each problem with its row, column and a suggested fix.", window: browser, in: app
        )
        waitUntilHittableAndTap(app.buttons["closeValidationButton"])

        openTableTool("columnOverrideButton", label: "Override Columns from File…", window: browser, in: app)
        waitUntilHittableAndTap(app.buttons["chooseOverrideFileButton"])
        let previewButton = app.buttons["previewColumnOverrideButton"]
        XCTAssertTrue(previewButton.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "table-tools-03-override-mapping",
            caption: "Each file column maps to a table column, a new column, or is ignored.", window: browser, in: app
        )
        waitUntilHittableAndTap(previewButton)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "columnOverrideAdd_comment[instrument]").firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "table-tools-04-override-preview",
            caption: "The preview shows which columns change and which are added before anything is saved.", window: browser, in: app
        )
        waitUntilHittableAndTap(app.buttons["commitColumnOverrideButton"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "columnOverrideResult").firstMatch.waitForExistence(timeout: 60))
        waitUntilHittableAndTap(app.buttons["doneColumnOverrideButton"])
        let afterOverride = try blocking { try await fixture.columnNames(tableID: tableID) }
        XCTAssertTrue(afterOverride.contains("comment[instrument]"), "\(afterOverride)")

        openTableTool("reorderBySchemaButton", label: "Reorder by Schema…", window: browser, in: app)
        let confirmReorder = app.buttons["confirmReorderBySchemaButton"]
        XCTAssertTrue(confirmReorder.waitForExistence(timeout: 15))
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, !confirmReorder.isEnabled { Thread.sleep(forTimeInterval: 0.2) }
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "table-tools-05-reorder",
            caption: "Reorder by Schema puts the columns in the order the chosen schemas define.", window: browser, in: app
        )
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
        let picker = firstExisting(app.segmentedControls["inventorySectionPicker"], app.radioGroups["inventorySectionPicker"], app.otherElements["inventorySectionPicker"])
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(firstExisting(picker.radioButtons["Instruments"], picker.buttons["Instruments"]))
        XCTAssertTrue(waitForTextAppearing("LTQ Orbitrap Velos", in: app, timeout: 10))
        waitUntilHittableAndTap(firstExisting(app.buttons["LTQ Orbitrap Velos"], findStaticText(containing: "LTQ Orbitrap Velos", in: app)))
        XCTAssertTrue(app.buttons["bookInstrumentButton"].waitForExistence(timeout: 10))

        let moreMenu = firstExisting(app.menuButtons["instrumentMoreMenu"], app.buttons["instrumentMoreMenu"], app.popUpButtons["instrumentMoreMenu"])
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)
        let filesItem = firstExisting(app.menuItems["instrumentFilesButton"], app.buttons["instrumentFilesButton"])
        XCTAssertTrue(filesItem.waitForExistence(timeout: 5))
        filesItem.click()
        let descriptionField = app.textFields["instrumentFileDescriptionField"]
        XCTAssertTrue(descriptionField.waitForExistence(timeout: 15))
        descriptionField.click()
        descriptionField.typeText("Operating guide for the LTQ Orbitrap Velos")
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
        captureScreenshot(
            lineup: "steps-macos", name: "instrument-files-01",
            caption: "Instrument Files keeps manuals, certificates and maintenance documents for the instrument.", in: app
        )
        waitUntilHittableAndTap(app.buttons["closeInstrumentFilesButton"])

        openTab("Jobs", in: app)
        tapToolbarAction(identifier: "metadataTablesBrowserButton", label: "Metadata Tables", in: app)
        let browser = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-tables-browser", "Metadata Tables")).firstMatch
        XCTAssertTrue(browser.waitForExistence(timeout: 10))
        let newTable = firstExisting(browser.buttons["newTableFromTemplateButton"], browser.toolbars.buttons["newTableFromTemplateButton"])
        XCTAssertTrue(newTable.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(newTable)
        let templatePicker = firstExisting(app.popUpButtons["createTableTemplatePicker"], app.buttons["createTableTemplatePicker"], app.menuButtons["createTableTemplatePicker"])
        XCTAssertTrue(templatePicker.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(templatePicker)
        let templateItem = app.menuItems[ManualAdminToolsFixture.tableTemplateName]
        XCTAssertTrue(templateItem.waitForExistence(timeout: 5))
        templateItem.click()
        let nameField = app.textFields["createTableNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.click()
        nameField.typeText(ManualAdminToolsFixture.templateTableName)
        replaceText(in: app.textFields["createTableSampleCountField"], with: "6", in: app)
        let labGroupPicker = firstExisting(app.popUpButtons["createTableLabGroupPicker"], app.buttons["createTableLabGroupPicker"], app.menuButtons["createTableLabGroupPicker"])
        XCTAssertTrue(labGroupPicker.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(labGroupPicker)
        let groupItem = app.menuItems[ManualAdminToolsFixture.labGroupName]
        XCTAssertTrue(groupItem.waitForExistence(timeout: 5))
        groupItem.click()
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "table-from-template-01",
            caption: "New Table from Template: pick a template, then name the table and set its samples and lab group.", window: browser, in: app
        )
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
        let row = browser.descendants(matching: .any).matching(identifier: "metadataTableRow_\(ManualAdminToolsFixture.templateTableName)").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1)
        captureScreenshot(
            lineup: "steps-macos", name: "table-from-template-02",
            caption: "The new table opens with the template's columns, ready to fill in.", window: browser, in: app
        )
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
        waitUntilHittableAndTap(bell)
        let inbox = app.windows.matching(NSPredicate(
            format: "identifier CONTAINS %@ OR title == %@", "system-notifications", "Notifications"
        )).firstMatch
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        let lowStockRow = inbox.descendants(matching: .any).matching(identifier: "notificationRow_\(ManualAdminToolsFixture.lowStockTitle)").firstMatch
        XCTAssertTrue(lowStockRow.waitForExistence(timeout: 15))
        XCTAssertTrue(inbox.descendants(matching: .any).matching(identifier: "notificationRow_\(ManualAdminToolsFixture.maintenanceDueTitle)").firstMatch.exists)
        XCTAssertFalse(inbox.descendants(matching: .any).matching(identifier: "notificationRow_\(ManualAdminToolsFixture.personMessageTitle)").firstMatch.exists)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "notifications-01-inbox",
            caption: "Notifications shows maintenance, booking and reagent alerts from the server. Unread ones are marked with a dot.",
            window: inbox, in: app
        )

        waitUntilHittableAndTap(lowStockRow)
        XCTAssertTrue(inbox.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["recordActionButton"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "notifications-02-opened",
            caption: "Clicking a reagent alert opens that reagent.", in: app
        )

        waitUntilHittableAndTap(bell)
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        let markAll = inbox.buttons["markAllNotificationsReadButton"]
        XCTAssertTrue(markAll.waitForExistence(timeout: 10))
        XCTAssertTrue(lowStockRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(markAll)
        let disabled = NSPredicate(format: "isEnabled == false")
        expectation(for: disabled, evaluatedWith: markAll)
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
        let engineMenu = firstExisting(app.menuButtons["jobDetailsSearchEngineSuggestions"], app.popUpButtons["jobDetailsSearchEngineSuggestions"], app.buttons["jobDetailsSearchEngineSuggestions"])
        XCTAssertTrue(engineMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(engineMenu)
        let engineItem = app.menuItems["MaxQuant"]
        XCTAssertTrue(engineItem.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "job-details-01-suggestions",
            caption: "Search engines and versions you used on earlier jobs are offered as suggestions.", in: app
        )
        engineItem.click()
        let versionMenu = firstExisting(app.menuButtons["jobDetailsSearchEngineVersionSuggestions"], app.popUpButtons["jobDetailsSearchEngineVersionSuggestions"], app.buttons["jobDetailsSearchEngineVersionSuggestions"])
        XCTAssertTrue(versionMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(versionMenu)
        let versionItem = app.menuItems["2.4.2"]
        XCTAssertTrue(versionItem.waitForExistence(timeout: 5))
        versionItem.click()
        replaceText(in: app.textFields["jobDetailsMethodField"], with: "DDA", in: app)
        replaceText(in: app.textFields["jobDetailsLocationField"], with: "Orbitrap Velos bench", in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "job-details-02-filled",
            caption: "Job Details: name, number of samples, search engine and version, method and location.", in: app
        )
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
        let picker = firstExisting(app.segmentedControls["inventorySectionPicker"], app.radioGroups["inventorySectionPicker"], app.otherElements["inventorySectionPicker"])
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(firstExisting(picker.radioButtons["Instruments"], picker.buttons["Instruments"]))
        XCTAssertTrue(waitForTextAppearing("LTQ Orbitrap Velos", in: app, timeout: 10))
        waitUntilHittableAndTap(firstExisting(app.buttons["LTQ Orbitrap Velos"], findStaticText(containing: "LTQ Orbitrap Velos", in: app)))
        XCTAssertTrue(app.buttons["bookInstrumentButton"].waitForExistence(timeout: 10))

        let addSupport = app.buttons["addSupportInformationButton"]
        XCTAssertTrue(addSupport.waitForExistence(timeout: 15))
        scrollDetailDown(clearOfBottomBar: addSupport, in: app)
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
            element.click()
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
        XCTAssertTrue(addContact.waitForExistence(timeout: 15))
        scrollDetailDown(clearOfBottomBar: addContact, in: app)
        waitUntilHittableAndTap(addContact)
        for (field, text) in [("contactNameField", "Field service desk"), ("contactEmailField", "service@example.org"), ("contactPhoneField", "+1 555 0100")] {
            let element = app.textFields[field]
            XCTAssertTrue(element.waitForExistence(timeout: 5), field)
            element.click()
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
        scrollDetailDown(clearOfBottomBar: contactRow, in: app)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "instrument-support-01",
            caption: "Support lists the vendor, manufacturer, serial number, service interval, warranty and contacts.", in: app
        )

        let files = app.buttons["maintenanceLogFiles_\(ManualAdminToolsFixture.maintenanceLogID)"]
        XCTAssertTrue(files.waitForExistence(timeout: 10))
        scrollDetailUp(untilVisible: files, in: app)
        waitUntilHittableAndTap(files)
        let noteField = firstExisting(app.textFields["maintenanceNoteField"], app.textViews["maintenanceNoteField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 10))
        noteField.click()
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
        captureScreenshot(
            lineup: "steps-macos", name: "instrument-maintenance-files-01",
            caption: "Notes & Files on a maintenance log: written notes and attached reports.", in: app
        )
        waitUntilHittableAndTap(app.buttons["closeMaintenanceAttachmentsButton"])

        let moreMenu = firstExisting(app.menuButtons["instrumentMoreMenu"], app.buttons["instrumentMoreMenu"], app.popUpButtons["instrumentMoreMenu"])
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)
        let accessItem = firstExisting(app.menuItems["instrumentAccessButton"], app.buttons["instrumentAccessButton"])
        XCTAssertTrue(accessItem.waitForExistence(timeout: 5))
        accessItem.click()
        let userSearch = app.textFields["instrumentAccessUserSearch"]
        XCTAssertTrue(userSearch.waitForExistence(timeout: 10))
        userSearch.click()
        userSearch.typeText("submitter")
        let grant = app.buttons["grantInstrumentAccess_submitter"]
        XCTAssertTrue(grant.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(grant)
        let manageToggle = firstExisting(app.checkBoxes["permissionManage_submitter"], app.switches["permissionManage_submitter"])
        XCTAssertTrue(manageToggle.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(manageToggle)
        var granted: [String: Any]?
        for _ in 0..<20 {
            granted = try blocking { try await fixture.permission(username: "submitter") }
            if granted?["can_manage"] as? Bool == true { break }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(granted?["can_manage"] as? Bool, true)
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "instrument-access-01",
            caption: "Instrument Access: who can view, book and manage this instrument.", in: app
        )
        waitUntilHittableAndTap(app.buttons["revokeInstrumentAccess_submitter"])
        for _ in 0..<20 {
            if try blocking({ try await fixture.permission(username: "submitter") }) == nil { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let removed = try blocking { try await fixture.permission(username: "submitter") }
        XCTAssertNil(removed)
        waitUntilHittableAndTap(app.buttons["closeInstrumentAccessButton"])

        openTab("Jobs", in: app)
        tapToolbarAction(identifier: "labGroupsButton", label: "Lab Groups", in: app)
        let groupsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "lab-group-manager", "Lab Groups")).firstMatch
        XCTAssertTrue(groupsWindow.waitForExistence(timeout: 10))
        let groupRow = groupsWindow.descendants(matching: .any).matching(identifier: "labGroupRow_\(ManualAdminToolsFixture.labGroupName)").firstMatch
        XCTAssertTrue(groupRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(groupRow)
        let cancelInvite = groupsWindow.buttons["cancelInvitation_\(ManualAdminToolsFixture.invitedEmail)"]
        XCTAssertTrue(cancelInvite.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos", name: "lab-group-invitations-01",
            caption: "Pending Invitations lists the invitations nobody has answered yet.", window: groupsWindow, in: app
        )
        waitUntilHittableAndTap(cancelInvite)
        let confirm = firstExisting(app.buttons["confirmCancelInvitationButton"], app.sheets.buttons["Cancel Invitation"], app.dialogs.buttons["Cancel Invitation"])
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.click()
        var statuses: [String] = []
        for _ in 0..<20 {
            statuses = try blocking { try await fixture.invitationStatuses() }
            if !statuses.isEmpty && statuses.allSatisfy({ $0 == "cancelled" }) { break }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(!statuses.isEmpty && statuses.allSatisfy { $0 == "cancelled" }, "\(statuses)")
    }

    @MainActor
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
    private func openTableTool(_ identifier: String, label: String, window: XCUIElement, in app: XCUIApplication) {
        tapToolbarAction(identifier: "tableToolsMenu", label: "Table Tools", window: window, in: app)
        let item = firstExisting(app.menuItems[identifier], app.menuItems[label])
        XCTAssertTrue(item.waitForExistence(timeout: 5), identifier)
        item.click()
    }

    @MainActor
    private func captureProtocols(in app: XCUIApplication) {
        openTab("Protocols", in: app)

        waitUntilHittableAndTap(app.buttons["newProtocolButton"])
        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "protocol-01-create", caption: "New Protocol prompts for a title, optional description, and visibility.", in: app)

        replaceText(in: titleField, with: "Rab10 starter culture", in: app)
        let descriptionField = firstExisting(app.textViews["newProtocolDescriptionField"], app.textFields["newProtocolDescriptionField"])
        if descriptionField.waitForExistence(timeout: 3) {
            descriptionField.click()
            descriptionField.typeText("Starter culture for Rab10 (1-181) expression.")
        }
        captureScreenshot(lineup: "steps-macos", name: "protocol-02-filled", caption: "Filling in the title and description for the protocol.", in: app)

        waitUntilHittableAndTap(app.buttons["createProtocolButton"])
        XCTAssertTrue(waitForTextAppearing("Rab10 starter culture", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-macos", name: "protocols-list", caption: "Protocols: your lab's reusable, versioned procedures.", in: app)

        let protocolCell = app.outlines.cells.containing(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Rab10 starter culture", "Rab10 starter culture")).firstMatch
        if protocolCell.waitForExistence(timeout: 5) {
            protocolCell.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.85)).click()
        } else {
            waitUntilHittableAndTap(findStaticText(containing: "Rab10 starter culture", in: app))
        }
        XCTAssertTrue(app.buttons["addSectionButton"].waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "protocol-03-detail", caption: "The new protocol opens on its detail pane, ready for sections.", in: app)

        waitUntilHittableAndTap(app.buttons["addSectionButton"])
        let sectionRow = findStaticText(containing: "New Section", in: app)
        if sectionRow.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(sectionRow)
        }
        let renameSectionButton = app.buttons["renameSectionButton"]
        XCTAssertTrue(renameSectionButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(renameSectionButton)
        let sectionField = firstExisting(app.textFields["addTextSheetField"], app.textViews["addTextSheetField"])
        XCTAssertTrue(sectionField.waitForExistence(timeout: 10))
        replaceText(in: sectionField, with: "Overnight culture", in: app)
        captureScreenshot(lineup: "steps-macos", name: "protocol-04-add-section", caption: "Renaming the newly added section in Edit Section.", in: app)

        waitUntilHittableAndTap(app.buttons["addTextSheetSaveButton"])
        XCTAssertTrue(waitForTextAppearing("Overnight culture", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "protocol-05-section-added", caption: "The section view before steps are added.", in: app)
        captureProtocolStepAndManage(in: app)
    }

    @MainActor
    private func captureProtocolStepAndManage(in app: XCUIApplication) {
        let addStepButton = app.buttons["addStepButton"]
        XCTAssertTrue(addStepButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(addStepButton)
        let stepDescField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"])
        XCTAssertTrue(stepDescField.waitForExistence(timeout: 10))
        stepDescField.click()
        stepDescField.typeText("Transfer the selected colony into 300 mL LB Broth Medium.")
        let durationField = app.textFields["stepDurationField"]
        if durationField.exists {
            replaceText(in: durationField, with: "20", in: app)
        }
        captureScreenshot(lineup: "steps-macos", name: "protocol-06-add-step", caption: "Adding a protocol step with its text and a 20 minute duration in the minutes box.", in: app)

        waitUntilHittableAndTap(app.buttons["addStepSaveButton"])
        XCTAssertTrue(waitForTextAppearing("Transfer the selected colony", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "protocol-07-step-added", caption: "The saved step with its duration shown underneath.", in: app)

        captureReagentTemplateTokens(in: app)

        tapToolbarAction(identifier: "rateProtocolButton", label: "Rate Protocol", in: app)
        let saveRatingButton = app.buttons["saveRatingButton"]
        XCTAssertTrue(saveRatingButton.waitForExistence(timeout: 10))
        let complexitySlider = app.sliders["complexityRatingSlider"]
        if complexitySlider.exists {
            complexitySlider.adjust(toNormalizedSliderPosition: 0.4)
        }
        let durationSlider = app.sliders["durationRatingSlider"]
        if durationSlider.exists {
            durationSlider.adjust(toNormalizedSliderPosition: 0.6)
        }
        captureScreenshot(lineup: "steps-macos", name: "protocol-08-rate", caption: "Rating a protocol on complexity and duration accuracy from 0 to 10.", in: app)
        waitUntilHittableAndTap(saveRatingButton)
        Thread.sleep(forTimeInterval: 0.5)

        tapToolbarAction(identifier: "manageProtocolAccessButton", label: "Manage Access", in: app)
        XCTAssertTrue(waitForTextAppearing("Manage Access", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "protocol-09-access", caption: "Manage Access lists the owner, editors, and viewers, and searches for users to add.", in: app)
        dismissTopSheet(in: app)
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
        replaceText(in: reagentNameField, with: "LB Broth Medium", in: app)
        let suggestionButton = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "reagentSuggestionButton", "LB Broth Medium (mL)")).firstMatch
        if suggestionButton.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(suggestionButton)
        } else {
            replaceText(in: reagentNameField, with: "LB Broth Medium", in: app)
            let unitPicker = firstExisting(app.buttons["reagentUnitPicker"], app.popUpButtons["reagentUnitPicker"], app.otherElements["reagentUnitPicker"])
            if unitPicker.waitForExistence(timeout: 3) {
                waitUntilHittableAndTap(unitPicker)
                let millilitreOption = app.menuItems["mL"]
                if millilitreOption.waitForExistence(timeout: 3) {
                    waitUntilHittableAndTap(millilitreOption)
                }
            }
        }

        let quantityField = app.textFields["reagentQuantityField"]
        XCTAssertTrue(quantityField.waitForExistence(timeout: 5))
        replaceText(in: quantityField, with: "300", in: app)

        waitUntilHittableAndTap(app.buttons["saveReagentButton"])
        Thread.sleep(forTimeInterval: 0.8)

        let editStepButton = app.buttons["editStepButton"]
        XCTAssertTrue(editStepButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(editStepButton)

        let stepDescField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"])
        XCTAssertTrue(stepDescField.waitForExistence(timeout: 10))
        replaceText(in: stepDescField, with: "Transfer the selected colony into ", in: app)
        captureScreenshot(lineup: "steps-macos", name: "protocol-13-insert-reagent-button", caption: "The Insert Reagent button opens a picker of attached reagents and their properties.", in: app)

        waitUntilHittableAndTap(app.buttons["insertReagentTokenButton"])
        XCTAssertTrue(app.buttons["reagentTokenOption_Quantity"].waitForExistence(timeout: 5))
        captureScreenshot(lineup: "steps-macos", name: "protocol-14-reagent-token-picker", caption: "Picking a property inserts the matching %id.property% token at the cursor.", in: app)

        waitUntilHittableAndTap(app.buttons["reagentTokenOption_Quantity"])
        stepDescField.typeText(" ")
        waitUntilHittableAndTap(app.buttons["insertReagentTokenButton"])
        waitUntilHittableAndTap(app.buttons["reagentTokenOption_Unit"])
        stepDescField.typeText(" ")
        waitUntilHittableAndTap(app.buttons["insertReagentTokenButton"])
        waitUntilHittableAndTap(app.buttons["reagentTokenOption_Name"])
        stepDescField.typeText(".")
        captureScreenshot(lineup: "steps-macos", name: "protocol-15-tokens-filled", caption: "A description built from literal text and inserted reagent tokens.", in: app)

        waitUntilHittableAndTap(app.buttons["addStepSaveButton"])
        XCTAssertTrue(waitForTextAppearing("LB Broth Medium", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "protocol-16-tokens-rendered", caption: "The saved step shows the resolved reagent values highlighted in place of the raw tokens.", in: app)

        let stepBack = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", "Back", "BackButton")).firstMatch
        if stepBack.waitForExistence(timeout: 3), stepBack.isHittable {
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
        captureScreenshot(lineup: "steps-macos", name: "session-01-create", caption: "New Session prompts for a run name, visibility, and attached protocols.", in: app)

        replaceText(in: nameField, with: "Rab10 Starter Culture Run", in: app)
        let protocolPickerRow = app.buttons["newSessionProtocolRow_Rab10 starter culture"]
        if protocolPickerRow.waitForExistence(timeout: 5) {
            protocolPickerRow.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).click()
            Thread.sleep(forTimeInterval: 0.3)
        }
        captureScreenshot(lineup: "steps-macos", name: "session-02-filled", caption: "Naming the session and selecting the Rab10 protocol.", in: app)

        waitUntilHittableAndTap(app.buttons["createSessionButton"])
        XCTAssertTrue(waitForTextAppearing("Rab10 Starter Culture Run", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-macos", name: "sessions-list", caption: "Sessions: your lab notebook for running a protocol step by step.", in: app)

        let sessionRow = findStaticText(containing: "Rab10 Starter Culture Run", in: app)
        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Transfer the selected colony", in: app, timeout: 15))
        captureScreenshot(lineup: "steps-macos", name: "session-03-detail", caption: "Selecting the session opens its attached protocol sections and steps.", in: app)

        let startTimerButton = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startStepTimerButton_")).firstMatch
        if startTimerButton.waitForExistence(timeout: 8) {
            waitUntilHittableAndTap(startTimerButton)
            Thread.sleep(forTimeInterval: 1.5)
        }
        captureScreenshot(lineup: "steps-macos", name: "session-04-timer-running", caption: "The step countdown timer running with Stop and Reset controls.", in: app)

        let addAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        XCTAssertTrue(addAnnotationButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(addAnnotationButton)
        let textOption = app.buttons["annotationKind_text"]
        XCTAssertTrue(textOption.waitForExistence(timeout: 8))
        captureScreenshot(lineup: "steps-macos", name: "session-05-annotation-picker", caption: "Add Annotation offers Text, Photo, Video, Sketch, calculators, Audio, and Booking.", in: app)

        waitUntilHittableAndTap(textOption)
        let noteField = firstExisting(app.textViews["noteTextField"], app.textFields["noteTextField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 8))
        noteField.click()
        noteField.typeText("Selected an isolated colony. Labelled the flask Rab10-01.")
        captureScreenshot(lineup: "steps-macos", name: "session-06-note-filled", caption: "Entering a text annotation for the current step.", in: app)

        waitUntilHittableAndTap(app.buttons["saveNoteButton"])
        XCTAssertTrue(waitForTextAppearing("Selected an isolated colony", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "session-07-annotation-added", caption: "The saved note attached directly beneath the running step.", in: app)
    }

    @MainActor
    private func captureJobs(in app: XCUIApplication) {
        openTab("Jobs", in: app)

        let newJobButton = app.buttons["newJobButton"]
        if newJobButton.waitForExistence(timeout: 3) && newJobButton.isHittable {
            waitUntilHittableAndTap(newJobButton)
        } else {
            let fileMenu = app.menuBars.menuBarItems["File"]
            XCTAssertTrue(fileMenu.waitForExistence(timeout: 5))
            fileMenu.click()
            let newJobMenuItem = app.menuItems["New Job…"]
            XCTAssertTrue(newJobMenuItem.waitForExistence(timeout: 5))
            newJobMenuItem.click()
        }
        let jobNameField = app.textFields["newJobNameField"]
        XCTAssertTrue(jobNameField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "job-01-create", caption: "New Job prompts for a name and job type.", in: app)

        replaceText(in: jobNameField, with: "HEp-3 dormancy (PXD036453)", in: app)
        captureScreenshot(lineup: "steps-macos", name: "job-02-filled", caption: "Naming the HEp-3 dormancy analysis job.", in: app)

        waitUntilHittableAndTap(app.buttons["createJobButton"])
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "gui-macos", name: "jobs-list", caption: "Jobs: submitting samples for instrument analysis and tracking metadata.", in: app)

        waitUntilHittableAndTap(jobRow)
        let funderField = app.textFields["jobFunderField"]
        XCTAssertTrue(funderField.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "job-03-draft", caption: "A newly created job opens in Draft status.", in: app)

        replaceText(in: funderField, with: "NIH NCI", in: app)
        let costCenterField = app.textFields["jobCostCenterField"]
        replaceText(in: costCenterField, with: "CC-4420", in: app)
        captureScreenshot(lineup: "steps-macos", name: "job-04-funding", caption: "Saving the Funder and Cost Center details on the draft job.", in: app)

        waitUntilHittableAndTap(app.buttons["saveJobDetailsButton"])
        Thread.sleep(forTimeInterval: 1.0)

        let labGroupRow = app.buttons["jobLabGroupRow_Translational Oncology Lab"]
        scrollDetailDown(untilVisible: labGroupRow, in: app)
        XCTAssertTrue(labGroupRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(labGroupRow)
        let assignStaffButton = app.buttons["assignStaffButton"]
        scrollDetailDown(untilVisible: assignStaffButton, in: app)
        XCTAssertTrue(assignStaffButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(assignStaffButton)
        let staffRow = app.buttons["staffMemberRow_testuser"]
        XCTAssertTrue(staffRow.waitForExistence(timeout: 10))
        staffRow.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).click()
        Thread.sleep(forTimeInterval: 0.4)
        waitUntilHittableAndTap(app.buttons["saveStaffAssignmentButton"])
        XCTAssertTrue(waitForTextAppearing("testuser", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "job-05-labgroup-staff", caption: "The job after assigning a lab group and staff member.", in: app)

        let createTableButton = app.buttons["createMetadataFromTemplateButton"]
        scrollDetailDown(untilVisible: createTableButton, in: app)
        XCTAssertTrue(createTableButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(createTableButton)
        let sampleCountField = app.textFields["metadataSampleCountField"]
        XCTAssertTrue(sampleCountField.waitForExistence(timeout: 10))
        replaceText(in: sampleCountField, with: "13", in: app)
        selectPickerOption(identifier: "templateCategoryFilterPicker", option: "All", in: app)
        let templateRow = app.buttons["metadataTemplateRow_HEp-3 dormancy template"]
        if !templateRow.waitForExistence(timeout: 5) {
            let searchField = app.textFields["templateSearchField"]
            if searchField.exists {
                replaceText(in: searchField, with: "HEp-3", in: app)
            }
        }
        XCTAssertTrue(templateRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(templateRow)
        captureScreenshot(lineup: "steps-macos", name: "job-06-create-table", caption: "Creating a metadata table from a template with 13 samples.", in: app)

        waitUntilHittableAndTap(app.buttons["createMetadataTableButton"])
        let openEditor = app.buttons["openMetadataEditorButton"]
        Thread.sleep(forTimeInterval: 2.0)
        scrollDetailDown(untilVisible: openEditor, in: app)
        XCTAssertTrue(openEditor.waitForExistence(timeout: 15))

        importCanonicalSDRFIntoLatestJobTable()

        scrollDetailDown(untilVisible: openEditor, in: app)
        waitUntilHittableAndTap(openEditor)
        let tableWindow = app.windows["Metadata Table"].waitForExistence(timeout: 10) ? app.windows["Metadata Table"] : app.windows.firstMatch
        let exportMenu = tableWindow.descendants(matching: .any).matching(identifier: "exportMenu").firstMatch
        XCTAssertTrue(exportMenu.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)
        captureScreenshot(lineup: "steps-macos", name: "job-07-metadata-populated", caption: "The Metadata Table window showing the populated SDRF sample rows.", window: tableWindow, in: app)

        waitUntilHittableAndTap(exportMenu)
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(lineup: "steps-macos", name: "job-08-export-menu", caption: "Exporting the metadata table as an SDRF file or Excel spreadsheet.", window: tableWindow, in: app)
        app.typeKey(.escape, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.3)
        app.typeKey("w", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.6)

        let submitButton = app.buttons["submitJobButton"]
        scrollDetailUp(untilVisible: submitButton, in: app)
        XCTAssertTrue(submitButton.waitForExistence(timeout: 10))
        submitButton.click()
        let disabledPredicate = NSPredicate(format: "enabled == false")
        let submitExpectation = expectation(for: disabledPredicate, evaluatedWith: submitButton)
        XCTAssertEqual(XCTWaiter.wait(for: [submitExpectation], timeout: 10), .completed)
        scrollDetailUpToTop(in: app)
        XCTAssertTrue(waitForTextAppearing("Submitted", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "job-09-submitted", caption: "After clicking Submit, the job moves from Draft to Submitted.", in: app)
    }

    @MainActor
    private func captureInventory(in app: XCUIApplication) {
        openTab("Inventory", in: app)

        tapStorageAddItem("New Location", buttonIdentifier: "newStorageLocationButton", in: app)
        let locNameField = app.textFields["storageLocationNameField"]
        XCTAssertTrue(locNameField.waitForExistence(timeout: 10))
        replaceText(in: locNameField, with: "Proteomics Freezer", in: app)
        selectPickerOption(identifier: "storageLocationTypePicker", option: "Freezer", in: app)
        let locDescField = app.textFields["storageLocationDescriptionField"]
        if locDescField.exists {
            replaceText(in: locDescField, with: "-80 C upright freezer in Room 312", in: app)
        }
        captureScreenshot(lineup: "steps-macos", name: "storage-01-create-location", caption: "Creating a freezer storage location with its room description.", in: app)

        waitUntilHittableAndTap(app.buttons["saveStorageLocationButton"])
        let freezerRow = app.buttons["storageLocationRow_Proteomics Freezer"]
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "gui-macos", name: "inventory-storage", caption: "Storage: a hierarchy of locations and the reagents stored in them.", in: app)

        waitUntilHittableAndTap(freezerRow)
        Thread.sleep(forTimeInterval: 0.6)

        tapStorageAddItem("New Location", buttonIdentifier: "newStorageLocationButton", in: app)
        XCTAssertTrue(locNameField.waitForExistence(timeout: 10))
        replaceText(in: locNameField, with: "Shelf 2", in: app)
        waitUntilHittableAndTap(app.buttons["saveStorageLocationButton"])
        XCTAssertTrue(waitForTextAppearing("Shelf 2", in: app, timeout: 10))

        tapStorageAddItem("Add Reagent", buttonIdentifier: "addStoredReagentButton", in: app)
        let reagentNameField = app.textFields["newStoredReagentNameField"]
        XCTAssertTrue(reagentNameField.waitForExistence(timeout: 10))
        replaceText(in: reagentNameField, with: "Trypsin Gold (MS Grade)", in: app)
        selectPickerOption(identifier: "newStoredReagentUnitPicker", option: "ug", in: app)
        let qtyField = app.textFields["newStoredReagentQuantityField"]
        replaceText(in: qtyField, with: "100", in: app)
        let lowStockField = app.textFields["newStoredReagentLowStockField"]
        if lowStockField.exists && lowStockField.isHittable {
            replaceText(in: lowStockField, with: "20", in: app)
        }
        captureScreenshot(lineup: "steps-macos", name: "storage-02-add-reagent", caption: "Adding Trypsin Gold with its unit, quantity, and low stock threshold.", in: app)

        waitUntilHittableAndTap(app.buttons["saveStoredReagentButton"])
        let reagentRow = app.descendants(matching: .any).matching(identifier: "storedReagentRow_Trypsin Gold (MS Grade)").firstMatch
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "storage-03-location-detail", caption: "Inside a storage location, showing its sub-location and stored reagent.", in: app)

        waitUntilHittableAndTap(reagentRow)
        let recordActionButton = app.buttons["recordActionButton"]
        XCTAssertTrue(recordActionButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(recordActionButton)
        let actionTypePicker = firstExisting(app.segmentedControls["reagentActionTypePicker"], app.radioGroups["reagentActionTypePicker"])
        if actionTypePicker.waitForExistence(timeout: 3) {
            let reserveButton = firstExisting(actionTypePicker.radioButtons["Reserve"], actionTypePicker.buttons["Reserve"])
            if reserveButton.exists { reserveButton.click() }
        }
        let actionQtyField = app.textFields["reagentActionQuantityField"]
        XCTAssertTrue(actionQtyField.waitForExistence(timeout: 5))
        replaceText(in: actionQtyField, with: "20", in: app)
        let actionNotesField = firstExisting(app.textFields["reagentActionNotesField"], app.textViews["reagentActionNotesField"])
        if actionNotesField.exists {
            actionNotesField.click()
            actionNotesField.typeText("HEp-3 digestion run 1")
        }
        waitUntilHittableAndTap(app.buttons["saveReagentActionButton"])
        XCTAssertTrue(waitForTextAppearing("80", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "storage-04-reagent-detail", caption: "Recording a reagent reservation updates Current Quantity and logs History.", in: app)

        let backButton = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", "Back", "BackButton")).firstMatch
        if backButton.exists && backButton.isHittable {
            backButton.click()
            Thread.sleep(forTimeInterval: 0.4)
        }

        let picker = firstExisting(app.segmentedControls["inventorySectionPicker"], app.radioGroups["inventorySectionPicker"], app.otherElements["inventorySectionPicker"])
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        let instrumentsSegment = firstExisting(picker.radioButtons["Instruments"], picker.buttons["Instruments"])
        XCTAssertTrue(instrumentsSegment.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(instrumentsSegment)
        XCTAssertTrue(waitForTextAppearing("LTQ Orbitrap Velos", in: app, timeout: 10))
        captureScreenshot(lineup: "gui-macos", name: "inventory-instruments", caption: "Instruments available for booking in the lab.", in: app)

        let instrumentRow = firstExisting(
            app.buttons["LTQ Orbitrap Velos"],
            findStaticText(containing: "LTQ Orbitrap Velos", in: app)
        )
        waitUntilHittableAndTap(instrumentRow)
        XCTAssertTrue(app.buttons["bookInstrumentButton"].waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "instrument-01-detail", caption: "Instrument detail shows info, bookings, metadata, and maintenance logs.", in: app)

        waitUntilHittableAndTap(app.buttons["bookInstrumentButton"])
        let bookingDescField = firstExisting(app.textFields["bookingDescriptionField"], app.textViews["bookingDescriptionField"])
        XCTAssertTrue(bookingDescField.waitForExistence(timeout: 8))
        bookingDescField.click()
        bookingDescField.typeText("HEp-3 dormancy LC-MS/MS batch 1")
        captureScreenshot(lineup: "steps-macos", name: "instrument-02-book", caption: "Booking an instrument with its start time and run description.", in: app)
        waitUntilHittableAndTap(app.buttons["saveBookingButton"])
        XCTAssertTrue(waitForTextAppearing("HEp-3 dormancy LC-MS/MS batch 1", in: app, timeout: 10))

        waitUntilHittableAndTap(app.buttons["logMaintenanceButton"])
        let maintDescField = firstExisting(app.textFields["maintenanceDescriptionField"], app.textViews["maintenanceDescriptionField"])
        XCTAssertTrue(maintDescField.waitForExistence(timeout: 8))
        maintDescField.click()
        maintDescField.typeText("Orbitrap mass calibration")
        let maintNotesField = firstExisting(app.textFields["maintenanceNotesField"], app.textViews["maintenanceNotesField"])
        if maintNotesField.exists {
            maintNotesField.click()
            maintNotesField.typeText("Pierce ESI positive ion mix, within 1 ppm.")
        }
        captureScreenshot(lineup: "steps-macos", name: "instrument-03-maintenance", caption: "Logging a routine maintenance calibration entry.", in: app)
        waitUntilHittableAndTap(app.buttons["saveMaintenanceLogButton"])
        Thread.sleep(forTimeInterval: 1.0)

        let addMetadataButton = app.buttons["addMetadataFieldButton"]
        scrollDetailDown(untilVisible: addMetadataButton, in: app)
        XCTAssertTrue(addMetadataButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(addMetadataButton)
        let colSearchField = app.textFields["addColumnSearchField"]
        XCTAssertTrue(colSearchField.waitForExistence(timeout: 8))
        replaceText(in: colSearchField, with: "instrument", in: app)
        let instrumentGroupRow = app.buttons["addColumnGroupRow_comment[instrument]"]
        XCTAssertTrue(instrumentGroupRow.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "instrument-04-add-metadata", caption: "Searching SDRF column templates for comment[instrument].", in: app)

        waitUntilHittableAndTap(instrumentGroupRow)
        let msProteomicsOption = app.buttons["addColumnSchemaOption_ms-proteomics"]
        if msProteomicsOption.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(msProteomicsOption)
        }
        Thread.sleep(forTimeInterval: 1.5)

        let instrumentColRow = app.buttons["metadataColumnRow_comment[instrument]"]
        scrollDetailDown(untilVisible: instrumentColRow, in: app)
        XCTAssertTrue(instrumentColRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(instrumentColRow)

        let editWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-value-editor", "Edit Value")).firstMatch
        XCTAssertTrue(editWindow.waitForExistence(timeout: 10))
        let valueField = firstExisting(editWindow.textFields["metadataValueField"], editWindow.textViews["metadataValueField"])
        XCTAssertTrue(valueField.waitForExistence(timeout: 10))
        replaceText(in: valueField, with: "Velos", in: app)
        let velosSuggestion = editWindow.buttons["ontologySuggestionRow_LTQ Orbitrap Velos"]
        XCTAssertTrue(velosSuggestion.waitForExistence(timeout: 15))
        captureScreenshot(lineup: "steps-macos", name: "instrument-05-metadata-autocomplete", caption: "Typing Velos shows live PSI-MS ontology suggestions with accession numbers and definitions.", window: editWindow, in: app)

        waitUntilHittableAndTap(velosSuggestion)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(((valueField.value as? String)?.contains("MS:1001742") == true) || waitForTextAppearing("NT=LTQ Orbitrap Velos;AC=MS:1001742", in: app, timeout: 5))
        captureScreenshot(lineup: "steps-macos", name: "instrument-06-metadata-filled", caption: "Selecting LTQ Orbitrap Velos fills in the validated SDRF value NT=LTQ Orbitrap Velos;AC=MS:1001742.", window: editWindow, in: app)

        tapToolbarAction(identifier: "saveMetadataValueButton", label: "Save", window: editWindow, in: app)
        Thread.sleep(forTimeInterval: 1.5)
        let savedTerm = findStaticText(containing: "NT=LTQ Orbitrap Velos;AC=MS:1001742", in: app)
        scrollDetailDown(untilVisible: savedTerm, in: app)
        XCTAssertTrue(waitForTextAppearing("NT=LTQ Orbitrap Velos;AC=MS:1001742", in: app, timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "instrument-07-metadata-saved", caption: "The saved SDRF instrument term appears under Metadata alongside maintenance logs.", in: app)
    }

    @MainActor
    private func captureStorageParity(in app: XCUIApplication) {
        openTab("Inventory", in: app)

        let freezerRow = app.buttons["storageLocationRow_Proteomics Freezer"]
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(freezerRow)
        Thread.sleep(forTimeInterval: 0.6)

        let optionsMenu = firstExisting(app.menuButtons["storageLocationOptionsMenu"], app.buttons["storageLocationOptionsMenu"])
        XCTAssertTrue(optionsMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(optionsMenu)
        let manageAccessItem = firstExisting(app.menuItems["Manage Access"], app.buttons["manageStorageAccessButton"])
        XCTAssertTrue(manageAccessItem.waitForExistence(timeout: 5))
        manageAccessItem.click()
        let labGroupRow = app.buttons["Translational Oncology Lab"]
        XCTAssertTrue(labGroupRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(labGroupRow)
        captureScreenshot(lineup: "steps-macos", name: "storage-05-location-access", caption: "Manage Access on a storage location chooses the lab groups whose members can use it and everything inside it.", in: app)
        waitUntilHittableAndTap(app.buttons["Cancel"])

        let reagentRow = app.descendants(matching: .any).matching(identifier: "storedReagentRow_Trypsin Gold (MS Grade)").firstMatch
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(reagentRow)

        let moreMenu = firstExisting(app.menuButtons["storedReagentMoreMenu"], app.buttons["storedReagentMoreMenu"])
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(moreMenu)
        let manageReagentAccessItem = firstExisting(app.menuItems["Manage Access"], app.buttons["manageStoredReagentAccessButton"])
        XCTAssertTrue(manageReagentAccessItem.waitForExistence(timeout: 5))
        manageReagentAccessItem.click()
        XCTAssertTrue(waitForTextAppearing("Manage Access", in: app, timeout: 10))
        let reagentLabGroupRow = app.buttons["Translational Oncology Lab"]
        XCTAssertTrue(reagentLabGroupRow.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(reagentLabGroupRow)
        captureScreenshot(lineup: "steps-macos", name: "storage-06-reagent-access", caption: "Manage Access on a stored reagent shares it with chosen lab groups, specific users, or everyone, beyond its owner.", in: app)
        waitUntilHittableAndTap(app.buttons["Cancel"])

        let moreMenu2 = firstExisting(app.menuButtons["storedReagentMoreMenu"], app.buttons["storedReagentMoreMenu"])
        waitUntilHittableAndTap(moreMenu2)
        let editItem = firstExisting(app.menuItems["Edit Reagent"], app.buttons["editStoredReagentButton"])
        XCTAssertTrue(editItem.waitForExistence(timeout: 5))
        editItem.click()
        let barcodeField = app.textFields["editStoredReagentBarcodeField"]
        XCTAssertTrue(barcodeField.waitForExistence(timeout: 10))
        replaceText(in: barcodeField, with: "7901234567890", in: app)
        captureScreenshot(lineup: "steps-macos", name: "storage-07-reagent-edit", caption: "Editing a stored reagent updates its storage location, molecular weight, barcode, expiration, low stock threshold, notes, and sharing, or deletes it.", in: app)
        waitUntilHittableAndTap(app.buttons["Cancel"])

        let addMetadataButton = app.buttons["addMetadataFieldButton"]
        scrollDetailDown(untilVisible: addMetadataButton, in: app)
        XCTAssertTrue(addMetadataButton.waitForExistence(timeout: 10))

        let reductionColRow = app.buttons["metadataColumnRow_comment[reduction reagent]"]
        if !reductionColRow.waitForExistence(timeout: 2) {
            waitUntilHittableAndTap(addMetadataButton)
            let colSearchField = app.textFields["addColumnSearchField"]
            XCTAssertTrue(colSearchField.waitForExistence(timeout: 8))
            replaceText(in: colSearchField, with: "reduction reagent", in: app)
            let reductionGroupRow = app.buttons["addColumnGroupRow_comment[reduction reagent]"]
            XCTAssertTrue(reductionGroupRow.waitForExistence(timeout: 10))
            captureScreenshot(lineup: "steps-macos", name: "storage-08-reagent-metadata-search", caption: "Searching SDRF column templates for comment[reduction reagent], the same way as on instruments.", in: app)

            waitUntilHittableAndTap(reductionGroupRow)
            let msProteomicsOption = app.buttons["addColumnSchemaOption_ms-proteomics"]
            if msProteomicsOption.waitForExistence(timeout: 5) {
                waitUntilHittableAndTap(msProteomicsOption)
            }
            Thread.sleep(forTimeInterval: 1.5)

            let reductionColRow2 = app.buttons["metadataColumnRow_comment[reduction reagent]"]
            scrollDetailDown(untilVisible: reductionColRow2, in: app)
            XCTAssertTrue(reductionColRow2.waitForExistence(timeout: 10))
            waitUntilHittableAndTap(reductionColRow2)

            let editWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-value-editor", "Edit Value")).firstMatch
            XCTAssertTrue(editWindow.waitForExistence(timeout: 10))
            let valueField = firstExisting(editWindow.textFields["metadataValueField"], editWindow.textViews["metadataValueField"])
            XCTAssertTrue(valueField.waitForExistence(timeout: 10))
            replaceText(in: valueField, with: "DTT", in: app)
            let dttSuggestion = editWindow.buttons["ontologySuggestionRow_Dithiothreitol (DTT)"]
            XCTAssertTrue(dttSuggestion.waitForExistence(timeout: 15))
            captureScreenshot(lineup: "steps-macos", name: "storage-09-reagent-metadata-autocomplete", caption: "Typing DTT shows live MS ontology suggestions for reduction reagents.", window: editWindow, in: app)

            waitUntilHittableAndTap(dttSuggestion)
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertTrue(((valueField.value as? String)?.contains("PRIDE:0000608") == true) || waitForTextAppearing("NT=Dithiothreitol (DTT);AC=PRIDE:0000608", in: app, timeout: 5))
            captureScreenshot(lineup: "steps-macos", name: "storage-10-reagent-metadata-filled", caption: "Selecting Dithiothreitol (DTT) fills in the formatted SDRF value NT=Dithiothreitol (DTT);AC=PRIDE:0000608.", window: editWindow, in: app)

            tapToolbarAction(identifier: "saveMetadataValueButton", label: "Save", window: editWindow, in: app)
            Thread.sleep(forTimeInterval: 1.0)
        } else {
            scrollDetailDown(untilVisible: reductionColRow, in: app)
            captureScreenshot(lineup: "steps-macos", name: "storage-10-reagent-metadata-filled", caption: "Selecting Dithiothreitol (DTT) fills in the formatted SDRF value NT=Dithiothreitol (DTT);AC=PRIDE:0000608.", in: app)
        }
    }

    @MainActor
    private func captureFavourites(in app: XCUIApplication) {
        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15))
        waitUntilHittableAndTap(jobRow)

        let commentRow = app.buttons["metadataColumnRow_comment[tool metadata]"]
        scrollDetailDown(untilVisible: commentRow, in: app)
        XCTAssertTrue(commentRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(commentRow)

        let editWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-value-editor", "Edit Value")).firstMatch
        XCTAssertTrue(editWindow.waitForExistence(timeout: 10))

        let scopePicker = firstExisting(editWindow.radioGroups["favouriteScopePicker"], editWindow.segmentedControls["favouriteScopePicker"])
        XCTAssertTrue(scopePicker.waitForExistence(timeout: 10))
        captureScreenshot(lineup: "steps-macos", name: "favourite-01-dialog", caption: "The Favourites section in the metadata value editor, with Personal, Lab Group and Global scopes.", window: editWindow, in: app)

        let displayNameField = editWindow.textFields["favouriteDisplayNameField"]
        XCTAssertTrue(displayNameField.waitForExistence(timeout: 5))
        replaceText(in: displayNameField, with: "SDRF tool version", in: app)
        captureScreenshot(lineup: "steps-macos", name: "favourite-02-displayname", caption: "An optional display name makes a favourite easier to recognise later.", window: editWindow, in: app)

        waitUntilHittableAndTap(editWindow.buttons["addFavourite_Personal"])
        Thread.sleep(forTimeInterval: 0.8)
        captureScreenshot(lineup: "steps-macos", name: "favourite-03-added", caption: "Add Current Value to Personal saves the favourite; it's now listed for this column.", window: editWindow, in: app)

        waitUntilHittableAndTap(editWindow.buttons["manageFavouritesButton"])
        let favouritesWindow = app.windows.matching(NSPredicate(format: "title CONTAINS %@", "Favourites")).firstMatch
        XCTAssertTrue(favouritesWindow.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(lineup: "steps-macos", name: "favourite-04-management", caption: "My Favourites lists personal, lab group and global favourites, with a delete action for each.", window: favouritesWindow, in: app)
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
        captureScreenshot(lineup: "steps-macos", name: "timer-01-step", caption: "A timed protocol step displays its duration alongside Start Timer.", in: app)

        waitUntilHittableAndTap(startTimerButton)
        let stopTimerButton = app.buttons["stopStepTimerButton_\(timerSuffix)"]
        XCTAssertTrue(stopTimerButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2.5)
        captureScreenshot(lineup: "steps-macos", name: "timer-02-running", caption: "Starting the timer counts down live with Stop and Reset controls and a pulsing running indicator.", in: app)

        waitUntilHittableAndTap(stopTimerButton)
        XCTAssertTrue(startTimerButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        captureScreenshot(lineup: "steps-macos", name: "timer-03-paused", caption: "Stopping the timer holds the remaining countdown, ready to Resume or Reset.", in: app)

        let resetTimerButton = app.buttons["resetStepTimerButton_\(timerSuffix)"]
        XCTAssertTrue(resetTimerButton.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(resetTimerButton)
        let confirmReset = app.buttons["confirmResetTimerButton_\(timerSuffix)"]
        XCTAssertTrue(confirmReset.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(confirmReset)
        Thread.sleep(forTimeInterval: 1.0)
        captureScreenshot(lineup: "steps-macos", name: "timer-04-reset", caption: "Reset restores the timer to the step's original 240:00 duration.", in: app)
    }

    @MainActor
    private func moveBenchToTimedStep(_ benchWindow: XCUIElement, in app: XCUIApplication) {
        let instructions = benchWindow.descendants(matching: .any)["benchStepInstructions"]
        XCTAssertTrue(instructions.waitForExistence(timeout: 10))
        let timedStep = NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Step 2 of", "Step 2 of")
        func onTimedStep() -> Bool {
            benchWindow.descendants(matching: .any).matching(timedStep).firstMatch.exists
        }
        if onTimedStep() { return }
        let nextStep = benchWindow.buttons["benchNextStepButton"]
        XCTAssertTrue(nextStep.waitForExistence(timeout: 10))
        nextStep.click()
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

        tapToolbarAction(identifier: "openBenchModeButton", label: "Bench Mode", in: app)
        let benchWindow = app.windows.matching(NSPredicate(format: "title CONTAINS %@", "Bench Mode")).firstMatch
        XCTAssertTrue(benchWindow.waitForExistence(timeout: 10))
        moveBenchToTimedStep(benchWindow, in: app)
        XCTAssertTrue(benchWindow.buttons["benchPushToTalkButton"].waitForExistence(timeout: 10))
        let floatButton = benchWindow.buttons["benchFloatOnTopToggle"]
        if floatButton.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(floatButton)
            Thread.sleep(forTimeInterval: 0.3)
        }
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-01-open",
            caption: "On macOS, Bench Mode opens in its own resizable two-pane window with a Float on Top toggle, step stage, hotkey guide, and desktop command bar.",
            window: benchWindow,
            in: app
        )

        let commandField = benchWindow.textFields["benchCommandTextField"]
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        replaceText(in: commandField, with: "Note: culture fully opaque in the morning", in: app)
        waitUntilHittableAndTap(benchWindow.buttons["benchRunCommandButton"])
        XCTAssertTrue(waitForTextAppearing("culture fully opaque in the morning", in: app, timeout: 10))

        replaceText(in: commandField, with: "Start timer", in: app)
        waitUntilHittableAndTap(benchWindow.buttons["benchRunCommandButton"])
        XCTAssertTrue(waitForTextAppearing("Timer started", in: app, timeout: 10))
        Thread.sleep(forTimeInterval: 1.0)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-02-command-timer",
            caption: "Voice, hotkey, or typed commands update timers and append step notes offline while keeping the audit log visible in the side inspector.",
            window: benchWindow,
            in: app
        )

        replaceText(in: commandField, with: "Reset timer", in: app)
        waitUntilHittableAndTap(benchWindow.buttons["benchRunCommandButton"])
        Thread.sleep(forTimeInterval: 0.5)

        replaceText(in: commandField, with: "Variation: shaken at 200 rpm instead of 180", in: app)
        waitUntilHittableAndTap(benchWindow.buttons["benchRunCommandButton"])
        let confirmButton = benchWindow.buttons["benchConfirmButton"]
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-03-confirmation",
            caption: "State-changing commands such as variations, reagent deductions, and metadata edits require explicit Confirm (C) or Cancel (Esc) approval.",
            window: benchWindow,
            in: app
        )

        waitUntilHittableAndTap(confirmButton)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(confirmButton.exists)

        let verbosityMenu = firstExisting(benchWindow.menuButtons["benchVerbosityMenu"], benchWindow.buttons["benchVerbosityMenu"])
        XCTAssertTrue(verbosityMenu.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(verbosityMenu)
        let fullReadbackItem = firstExisting(app.menuItems["Full Readback"], app.buttons["Full Readback"])
        XCTAssertTrue(fullReadbackItem.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-04-controls-menu",
            caption: "Switch audio feedback verbosity, toggle on-device wake word, and adjust lab noise sensitivity directly from the Bench Mode window toolbar.",
            window: benchWindow,
            in: app
        )

        app.typeKey(.escape, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.4)
        waitUntilHittableAndTap(benchWindow.buttons["closeBenchModeButton"])
        Thread.sleep(forTimeInterval: 0.6)

        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] %@ OR title CONTAINS[c] %@", "settings", "Settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForTextAppearing("Appearance", in: app, timeout: 10))
        let targetWindow = settingsWindow
        let transcriptionRow = firstExisting(
            targetWindow.buttons["settingsSidebarItem_transcription"],
            targetWindow.staticTexts["Transcription"],
            app.staticTexts["Transcription"]
        )
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(transcriptionRow)
        let wakeWordField = firstExisting(targetWindow.textFields["wakeWordPhraseField"], app.textFields["wakeWordPhraseField"])
        scrollDetailDown(untilVisible: wakeWordField, in: app)
        XCTAssertTrue(wakeWordField.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        captureScreenshot(
            lineup: "steps-macos",
            name: "bench-05-settings",
            caption: "Settings > Transcription lets you download the offline sherpa-onnx wake-word model, customize the wake phrase, choose lab noise sensitivity, and add domain vocabulary.",
            window: targetWindow,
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
    private func selectPickerOption(identifier: String, option: String, in app: XCUIApplication) {
        let picker = firstExisting(app.popUpButtons[identifier], app.buttons[identifier])
        guard picker.waitForExistence(timeout: 5) else { return }
        waitUntilHittableAndTap(picker)
        let item = firstExisting(app.menuItems[option], app.buttons[option])
        if item.waitForExistence(timeout: 3) {
            item.click()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func tapStorageAddItem(_ label: String, buttonIdentifier: String, in app: XCUIApplication) {
        let menu = firstExisting(app.menuButtons["storageAddMenu"], app.buttons["storageAddMenu"])
        if menu.waitForExistence(timeout: 5) {
            waitUntilHittableAndTap(menu)
            let item = firstExisting(app.menuItems[label], app.buttons[buttonIdentifier], app.buttons[label])
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            item.click()
            return
        }
        let direct = app.buttons[buttonIdentifier]
        XCTAssertTrue(direct.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(direct)
    }

    @MainActor
    private func tapToolbarAction(identifier: String, label: String, window targetWindow: XCUIElement? = nil, in app: XCUIApplication) {
        let window = targetWindow ?? app.windows.firstMatch
        let direct = firstExisting(window.buttons[identifier], window.menuButtons[identifier])
        if direct.waitForExistence(timeout: 3) && direct.isHittable {
            waitUntilHittableAndTap(direct)
            return
        }
        let overflow = firstExisting(window.popUpButtons["more toolbar items"], window.buttons["more toolbar items"], window.buttons["More"])
        XCTAssertTrue(overflow.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(overflow)
        let predicate = NSPredicate(format: "title == %@ OR label == %@ OR title BEGINSWITH %@ OR label BEGINSWITH %@", label, label, label, label)
        let item = firstExisting(overflow.menuItems[label], overflow.menuItems.matching(predicate).firstMatch, app.menuItems[label], app.buttons.matching(predicate).firstMatch)
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
    }

    @MainActor
    private func openTab(_ label: String, in app: XCUIApplication) {
        let tab = app.buttons["tab_\(label)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        waitUntilHittableAndTap(tab)
        Thread.sleep(forTimeInterval: 0.5)
    }

    @MainActor
    private func dismissTopSheet(in app: XCUIApplication) {
        let doneButton = app.buttons["Done"]
        if doneButton.waitForExistence(timeout: 3) {
            doneButton.click()
            Thread.sleep(forTimeInterval: 0.4)
            return
        }
        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) {
            cancelButton.click()
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    @MainActor
    private func captureScreenshot(
        lineup: String, name: String, caption: String, window: XCUIElement? = nil, includingOpenMenus: Bool = false,
        in app: XCUIApplication
    ) {
        let okButton = firstExisting(app.alerts.buttons["OK"], app.sheets.buttons["OK"])
        if okButton.exists {
            okButton.click()
            Thread.sleep(forTimeInterval: 0.4)
        }
        let targetWindow = window ?? app.windows.firstMatch
        let attachmentName = "\(lineup)--\(name)"
        let attachment: XCTAttachment
        if includingOpenMenus, targetWindow.exists, let image = windowWithOpenMenusImage(targetWindow, in: app) {
            attachment = XCTAttachment(image: image)
        } else {
            let screenshot = targetWindow.exists ? targetWindow.screenshot() : XCUIScreen.main.screenshot()
            attachment = XCTAttachment(screenshot: screenshot)
        }
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
        captions[attachmentName] = ManualShotEntry(lineup: lineup, name: name, caption: caption)
    }

    @MainActor
    private func windowWithOpenMenusImage(_ window: XCUIElement, in app: XCUIApplication) -> NSImage? {
        let menuFrames = app.menus.allElementsBoundByIndex.filter(\.exists).map(\.frame).filter { !$0.isEmpty }
        let windowFrame = window.frame
        let menuBounds = menuFrames.reduce(CGRect.null) { $0.union($1) }
        let region = menuBounds.isNull ? windowFrame : CGRect(
            x: windowFrame.minX, y: windowFrame.minY,
            width: max(windowFrame.maxX, menuBounds.maxX) - windowFrame.minX,
            height: menuBounds.maxY - windowFrame.minY + 16
        )
        let full = XCUIScreen.main.screenshot().image
        guard let cgImage = full.cgImage(forProposedRect: nil, context: nil, hints: nil), let screen = NSScreen.main else { return nil }
        let scale = CGFloat(cgImage.width) / screen.frame.width
        let pixels = CGRect(x: region.minX * scale, y: region.minY * scale, width: region.width * scale, height: region.height * scale)
            .intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        guard let cropped = cgImage.cropping(to: pixels.integral) else { return nil }
        return NSImage(cgImage: cropped, size: NSSize(width: pixels.width / scale, height: pixels.height / scale))
    }

    @MainActor
    func testTwoUsersOnOneServerGetSeparateNotebooks() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)
        openAccountMenuItem("switchInstanceButton", title: "Switch Instance…", in: app)

        signIn(app, username: "seconduser", password: "seconduser123")
        waitForSignInSyncToFinish(in: app)
        openAccountMenuItem("signOutButton", title: "Sign Out", in: app)

        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "knownInstanceRow_"))
        let secondRow = rows.matching(NSPredicate(format: "label CONTAINS %@", "seconduser")).firstMatch
        let firstRow = rows.matching(NSPredicate(format: "label CONTAINS %@", "testuser")).firstMatch
        XCTAssertTrue(secondRow.waitForExistence(timeout: 15), "The second user should get their own known instance")
        XCTAssertTrue(firstRow.exists, "The first user's known instance should still be listed")
        XCTAssertEqual(rows.count, 2, "Each user on the same server should have a separate entry")

        secondRow.click()
        XCTAssertTrue(app.staticTexts["signInHint"].waitForExistence(timeout: 10), "A signed-out user's notebook should ask for sign-in")
        XCTAssertEqual(app.textFields["usernameField"].value as? String, "seconduser")
        XCTAssertTrue(app.textFields["serverURLField"].exists, "A signed-out user's notebook must not open")
        XCTAssertFalse(app.buttons["tab_Protocols"].exists, "A signed-out user's notebook must not open")

        firstRow.click()
        XCTAssertTrue(app.buttons["tab_Protocols"].waitForExistence(timeout: 15), "The first user's notebook should open with their stored sign-in")
    }

    @MainActor
    private func openAccountMenuItem(_ identifier: String, title: String, in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["tab_Protocols"].waitForExistence(timeout: 15))
        let accountMenu = firstExisting(app.buttons["accountMenu"], app.menuButtons["accountMenu"])
        let item: XCUIElement
        if accountMenu.waitForExistence(timeout: 3) {
            waitUntilHittableAndTap(accountMenu, timeout: 10)
            item = firstExisting(app.menuItems[identifier], app.buttons[identifier])
        } else {
            let overflow = app.popUpButtons["more toolbar items"]
            XCTAssertTrue(overflow.waitForExistence(timeout: 5), "Neither the account menu nor a toolbar overflow menu was found")
            overflow.click()
            let overflowAccount = overflow.menuItems.matching(NSPredicate(format: "title == %@", "Account")).firstMatch
            XCTAssertTrue(overflowAccount.waitForExistence(timeout: 5), "The toolbar overflow menu has no Account entry")
            overflowAccount.hover()
            item = overflowAccount.menuItems.matching(NSPredicate(format: "title == %@", title)).firstMatch
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(title) not found in the account menu")
        item.click()
        XCTAssertTrue(app.textFields["serverURLField"].waitForExistence(timeout: 15))
    }

    @MainActor
    private func signIn(_ app: XCUIApplication, username: String = "testuser", password: String = "testuser123") {
        let serverURLField = app.textFields["serverURLField"]
        if !serverURLField.waitForExistence(timeout: 5) {
            let accountMenu = firstExisting(app.menuButtons["accountMenu"], app.buttons["accountMenu"])
            if accountMenu.waitForExistence(timeout: 5) {
                accountMenu.click()
                let signOutItem = firstExisting(app.menuItems["signOutButton"], app.buttons["signOutButton"])
                if signOutItem.waitForExistence(timeout: 5) {
                    signOutItem.click()
                }
            }
        }
        XCTAssertTrue(serverURLField.waitForExistence(timeout: 15))
        replaceText(in: serverURLField, with: baseURL, in: app)

        let usernameField = app.textFields["usernameField"]
        replaceText(in: usernameField, with: username, in: app)

        let passwordField = app.secureTextFields["passwordField"]
        passwordField.click()
        passwordField.typeText(password)

        app.buttons["signInButton"].click()
        let preloadNotNow = firstExisting(app.alerts.buttons["Not Now"], app.sheets.buttons["Not Now"])
        if preloadNotNow.waitForExistence(timeout: 3) {
            preloadNotNow.click()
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
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(newText, forType: .string)
        for _ in 0..<3 {
            field.click()
            field.typeKey("a", modifierFlags: .command)
            field.typeKey("v", modifierFlags: .command)
            if field.value as? String == newText { return }
        }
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
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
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
    private func scrollDetailDown(untilVisible element: XCUIElement, in app: XCUIApplication, maxScrolls: Int = 10) {
        let window = app.windows.firstMatch
        let anchor = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<maxScrolls {
            if element.exists, element.isHittable, window.frame.contains(element.frame) { return }
            anchor.scroll(byDeltaX: 0, deltaY: -280)
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func scrollDetailDown(clearOfBottomBar element: XCUIElement, in app: XCUIApplication, maxScrolls: Int = 40) {
        let window = app.windows.firstMatch
        let anchor = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<maxScrolls {
            let frame = window.frame
            let safeArea = CGRect(x: frame.minX, y: frame.minY + 80, width: frame.width, height: frame.height - 200)
            if element.exists, element.isHittable, safeArea.contains(element.frame) { return }
            anchor.scroll(byDeltaX: 0, deltaY: -280)
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func scrollDetailUp(untilVisible element: XCUIElement, in app: XCUIApplication, maxScrolls: Int = 10) {
        let window = app.windows.firstMatch
        let anchor = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<maxScrolls {
            if element.exists, element.isHittable, window.frame.contains(element.frame) { return }
            anchor.scroll(byDeltaX: 0, deltaY: 280)
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func scrollDetailUpToTop(in app: XCUIApplication) {
        let window = app.windows.firstMatch
        let anchor = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<4 {
            anchor.scroll(byDeltaX: 0, deltaY: 400)
            Thread.sleep(forTimeInterval: 0.2)
        }
    }
}
#endif
