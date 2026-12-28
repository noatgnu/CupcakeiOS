
import XCTest

#if os(iOS)
import UIKit
#endif

final class CupcakeOfflineFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testReenteringSameProtocolAfterBackNavigatesCorrectly() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("This regression is specific to compact width's push navigation. Regular width (iPad/Mac) shows detail inline with nothing to pop.")
        }
        #else
        throw XCTSkip("This regression is specific to compact width's push navigation. Regular width (iPad/Mac) shows detail inline with nothing to pop.")
        #endif
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText("Reentry Test")
        app.buttons["createProtocolButton"].press()

        let protocolRow = app.staticTexts["Reentry Test"]
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5))
        protocolRow.press()

        XCTAssertTrue(app.navigationBars["Reentry Test"].waitForExistence(timeout: 5), "Should navigate into the protocol on first tap")

        navigateBack(in: app)
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5), "Should be back at the protocol list")

        protocolRow.press()
        XCTAssertTrue(app.navigationBars["Reentry Test"].waitForExistence(timeout: 5), "Re-entering the same protocol after backing out should navigate in again, not freeze")
    }

    @MainActor
    func testOfflineProtocolSessionAndAnnotationFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5), "Login screen should show a Continue Offline button")

        continueOfflineButton.press()

        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)

        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText("Sample Prep")
        app.buttons["createProtocolButton"].press()

        let protocolRow = app.staticTexts["Sample Prep"]
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5))
        protocolRow.press()

        tapToolbarButton("addSectionButton", label: "Add Section", in: app)

        let defaultSectionHeader = app.staticTexts["New Section 1"]
        XCTAssertTrue(defaultSectionHeader.waitForExistence(timeout: 5), "A new section should appear instantly with a default name")

        app.buttons["renameSectionButton"].firstMatch.press()

        let renameField = firstExisting(app.textViews["addTextSheetField"], app.textFields["addTextSheetField"])
        XCTAssertTrue(renameField.waitForExistence(timeout: 5))
        selectAllAndReplace(renameField, with: "Analysis")
        app.buttons["addTextSheetSaveButton"].press()

        XCTAssertTrue(app.staticTexts["Analysis"].waitForExistence(timeout: 5), "The section should show its new name")

        let addStepButton = app.buttons["addStepButton"].firstMatch
        XCTAssertTrue(addStepButton.waitForExistence(timeout: 5))
        let stepField = openAddStepSheet(tapping: addStepButton, in: app)
        stepField.press()
        stepField.typeText("Run the assay")

        let stepDurationField = app.textFields["stepDurationField"]
        XCTAssertTrue(stepDurationField.waitForExistence(timeout: 5))
        stepDurationField.press()
        stepDurationField.typeText("15")

        app.buttons["addStepSaveButton"].press()

        XCTAssertTrue(elementContaining("Run the assay", in: app).waitForExistence(timeout: 5), "The manually-added step should show its description")
        XCTAssertTrue(elementContaining("15m", in: app).waitForExistence(timeout: 5), "The manually-added step should show its entered duration")
        XCTAssertTrue(app.staticTexts["Analysis (15m)"].waitForExistence(timeout: 5), "The section's duration should auto-update to the sum of its steps' durations")

        elementContaining("Run the assay", in: app).press()
        app.buttons["attachReagentButton"].firstMatch.press()

        let reagentNameField = app.textFields["reagentNameField"]
        XCTAssertTrue(reagentNameField.waitForExistence(timeout: 5))
        reagentNameField.press()
        reagentNameField.typeText("NaOH")

        selectPickerOption("reagentUnitPicker", option: "mL", in: app)

        let reagentQuantityField = app.textFields["reagentQuantityField"]
        reagentQuantityField.press()
        reagentQuantityField.typeText("10")

        app.buttons["saveReagentButton"].press()

        XCTAssertTrue(elementContaining("NaOH: 10 mL", in: app).waitForExistence(timeout: 5), "The attached reagent should appear in the step's own detail screen")
        navigateBack(in: app)

        openStartSessionSheet(in: app)
        app.buttons["startSessionButton"].press()

        let addStepAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        XCTAssertTrue(addStepAnnotationButton.waitForExistence(timeout: 5))
        addStepAnnotationButton.press()

        let textKindButton = app.buttons["annotationKind_text"].firstMatch
        XCTAssertTrue(textKindButton.waitForExistence(timeout: 5))
        textKindButton.press()

        let noteField = firstExisting(app.textViews["noteTextField"], app.textFields["noteTextField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 5))
        noteField.press()
        noteField.typeText("Gloves are on.")

        app.buttons["saveNoteButton"].press()

        let savedAnnotation = app.staticTexts["Gloves are on."]
        XCTAssertTrue(savedAnnotation.waitForExistence(timeout: 5), "The locally-created annotation should appear without any network access")
    }

    @MainActor
    func testStorageAndInstrumentTabsShowEmptyState() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Inventory", in: app)
        XCTAssertTrue(app.staticTexts["No Sublocations"].waitForExistence(timeout: 5), "Storage section should show its empty state with no synced data")

        tapSegment("Instruments", in: app)
        XCTAssertTrue(app.staticTexts["No Instruments"].waitForExistence(timeout: 5), "Instruments section should show its empty state with no synced data")
    }

    @MainActor
    func testOfflineOntologyDataImportsTissueTable() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Protocols", in: app)
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app)
        #endif

        let ontologyLink = elementContaining("Offline Ontology Data", in: app)
        XCTAssertTrue(ontologyLink.waitForExistence(timeout: 5))
        ontologyLink.press()

        let tissueImportButton = app.buttons["importOntologyButton_tissue"]
        #if os(iOS)
        let ontologyList = app.collectionViews["offlineOntologyDataList"]
        XCTAssertTrue(ontologyList.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["importOntologyButton_bto"].waitForExistence(timeout: 15))
        for _ in 0..<6 where !tissueImportButton.isHittable {
            ontologyList.swipeUp()
        }
        #endif
        XCTAssertTrue(tissueImportButton.waitForExistence(timeout: 5), "The live manifest should load and show a Tissue row")
        tissueImportButton.press()

        XCTAssertTrue(elementContaining("Imported", in: app).waitForExistence(timeout: 20), "Tissue import should complete and show an 'Imported' timestamp")
    }

    @MainActor
    func testSettingsWindowShowsATitle() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Protocols", in: app)
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app)
        #endif

        XCTAssertTrue(elementContaining("Appearance", in: app).waitForExistence(timeout: 10))
        #if os(macOS)
        let settingsWindow = app.windows.matching(NSPredicate(format: "title == %@ OR identifier BEGINSWITH %@", "Settings", "settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 5), "The Settings window should open")
        XCTAssertEqual(settingsWindow.title, "Settings", "The Settings window should expose the \"Settings\" title")
        #else
        let titlePredicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Settings", "Settings")
        let titleText = app.staticTexts.matching(titlePredicate).firstMatch
        XCTAssertTrue(titleText.waitForExistence(timeout: 5), "The Settings window/sheet should show a visible \"Settings\" title text, not just a bare Done button")
        #endif
    }

    @MainActor
    func testCreateProjectOffline() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Jobs", in: app)
        tapToolbarButton("projectsLink", label: "Projects", in: app)
        tapToolbarButton("newProjectButton", label: "New Project", in: app)

        let projectNameField = app.textFields["newProjectNameField"]
        XCTAssertTrue(projectNameField.waitForExistence(timeout: 5))
        projectNameField.press()
        projectNameField.typeText("Proteomics Study")
        app.buttons["createProjectButton"].press()

        XCTAssertTrue(elementContaining("Proteomics Study", in: app).waitForExistence(timeout: 5), "The new project should appear in the Projects list")
    }

    @MainActor
    func testMissingRecordsShowBadgesAndLeaveLists() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-seed-missing-resources"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Inventory", in: app)
        let shelfRow = app.buttons["storageLocationRow_Missing Test Shelf"]
        XCTAssertTrue(shelfRow.waitForExistence(timeout: 5))
        shelfRow.press()
        XCTAssertTrue(elementContaining("Available Buffer", in: app).waitForExistence(timeout: 5))
        let deletedStock = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Deleted Trypsin")).firstMatch
        XCTAssertFalse(deletedStock.exists, "A stored reagent the server no longer has should not be listed")

        navigateBack(in: app)
        tapTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_Missing references job").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 5))
        XCTAssertTrue(elementContaining("Archived Proteomics Study · Missing", in: app).waitForExistence(timeout: 5), "The job list should mark the deleted project")
        jobRow.press()
        XCTAssertTrue(
            elementContaining("Archived Proteomics Study · Missing", in: app).waitForExistence(timeout: 5),
            "The job's deleted project should keep its name with a Missing badge"
        )
        XCTAssertTrue(
            elementContaining("Retired Q Exactive · Missing", in: app).waitForExistence(timeout: 5),
            "The job's deleted instrument should keep its name with a Missing badge"
        )

        navigateBack(in: app)
        tapToolbarButton("projectsLink", label: "Projects", in: app)
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Archived Proteomics Study"].exists, "A deleted project should not be offered in the Projects list")
    }

    @MainActor
    func testCreateJobOffline() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Jobs", in: app)
        tapToolbarButton("newJobButton", label: "New Job", in: app)

        let jobNameField = app.textFields["newJobNameField"]
        XCTAssertTrue(jobNameField.waitForExistence(timeout: 5))
        jobNameField.press()
        jobNameField.typeText("LC-MS Run 1")

        app.buttons["createJobButton"].press()

        let jobRow = elementContaining("LC-MS Run 1", in: app)
        XCTAssertTrue(jobRow.waitForExistence(timeout: 5), "The newly-created job should appear in the Jobs list")

        jobRow.press()
        XCTAssertTrue(elementContaining("Pending sync", in: app).waitForExistence(timeout: 5), "A standalone-mode job has no serverID, so it should show as pending sync")

        let submitButton = app.buttons["submitJobButton"]
        XCTAssertTrue(submitButton.waitForExistence(timeout: 5))
        XCTAssertFalse(submitButton.isEnabled, "Submit should stay disabled until the job has actually synced to the server")

        let createMetadataButton = app.buttons["createMetadataFromTemplateButton"]
        XCTAssertTrue(createMetadataButton.waitForExistence(timeout: 5))
        XCTAssertFalse(createMetadataButton.isEnabled, "Creating a metadata table needs a synced job serverID too")

        XCTAssertFalse(app.descendants(matching: .any)["jobLabGroupPicker"].exists, "Lab group assignment needs a serverID, so its whole section shouldn't render for an unsynced job")

        let bookInstrumentButton = app.buttons["bookInstrumentForJobButton"]
        XCTAssertTrue(bookInstrumentButton.waitForExistence(timeout: 5))
        XCTAssertFalse(bookInstrumentButton.isEnabled, "Booking an instrument needs both a synced job serverID and an existing metadata table")
    }

    @MainActor
    func testAddStoredReagentAndBookInstrumentOffline() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-seed-storage-instrument"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Inventory", in: app)

        let shelfRow = app.buttons["storageLocationRow_Test Shelf"]
        XCTAssertTrue(shelfRow.waitForExistence(timeout: 5))
        shelfRow.press()

        tapMenuItem("storageAddMenu", item: "Add Reagent", in: app)

        let reagentNameField = app.textFields["newStoredReagentNameField"]
        XCTAssertTrue(reagentNameField.waitForExistence(timeout: 5))
        reagentNameField.press()
        reagentNameField.typeText("NaCl")

        selectPickerOption("newStoredReagentUnitPicker", option: "g", in: app)

        let quantityField = app.textFields["newStoredReagentQuantityField"]
        quantityField.press()
        quantityField.typeText("500")

        app.buttons["saveStoredReagentButton"].press()

        let reagentRow = elementContaining("NaCl", in: app)
        XCTAssertTrue(reagentRow.waitForExistence(timeout: 5), "The newly-added reagent should appear in the location's list")

        reagentRow.press()

        app.buttons["recordActionButton"].press()

        let reserveSegment = firstExisting(app.radioButtons["Reserve"], app.buttons["Reserve"])
        XCTAssertTrue(reserveSegment.waitForExistence(timeout: 5), "\"Reserve\" segment not found")
        reserveSegment.press()

        let actionQuantityField = app.textFields["reagentActionQuantityField"]
        XCTAssertTrue(actionQuantityField.waitForExistence(timeout: 5))
        actionQuantityField.press()
        actionQuantityField.typeText("50")

        app.buttons["saveReagentActionButton"].press()

        XCTAssertTrue(elementContaining("Reserve 50", in: app).waitForExistence(timeout: 5), "The recorded action should appear in the reagent's history")
        XCTAssertTrue(elementContaining("450", in: app).waitForExistence(timeout: 5), "Current Quantity should reflect the reserve action immediately, offline")

        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.navigationBars.buttons.element(boundBy: 0).press()
        }
        #endif
        tapSegment("Instruments", in: app)

        let instrumentRow = elementContaining("Test Centrifuge", in: app)
        XCTAssertTrue(instrumentRow.waitForExistence(timeout: 5))
        instrumentRow.press()

        tapToolbarButton("bookInstrumentButton", label: "Book", in: app)

        let descriptionField = app.textFields["bookingDescriptionField"]
        XCTAssertTrue(descriptionField.waitForExistence(timeout: 5))
        descriptionField.press()
        descriptionField.typeText("Spin down samples")

        app.buttons["saveBookingButton"].press()

        XCTAssertTrue(app.staticTexts["Spin down samples"].waitForExistence(timeout: 5), "The newly-created booking should appear in the instrument's Bookings section")
    }

    @MainActor
    func testCalculatorMolarityAndSketchAnnotationsOffline() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText("Annotation Types Test")
        app.buttons["createProtocolButton"].press()

        let protocolRow = app.staticTexts["Annotation Types Test"]
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5))
        protocolRow.press()

        tapToolbarButton("addSectionButton", label: "Add Section", in: app)
        let defaultSectionHeader = app.staticTexts["New Section 1"]
        XCTAssertTrue(defaultSectionHeader.waitForExistence(timeout: 5))

        app.buttons["renameSectionButton"].firstMatch.press()
        let renameField = firstExisting(app.textViews["addTextSheetField"], app.textFields["addTextSheetField"])
        XCTAssertTrue(renameField.waitForExistence(timeout: 5))
        selectAllAndReplace(renameField, with: "Analysis")
        app.buttons["addTextSheetSaveButton"].press()
        XCTAssertTrue(app.staticTexts["Analysis"].waitForExistence(timeout: 5))

        let addStepButton = app.buttons["addStepButton"].firstMatch
        XCTAssertTrue(addStepButton.waitForExistence(timeout: 5))
        let stepField = openAddStepSheet(tapping: addStepButton, in: app)
        stepField.press()
        stepField.typeText("Mix reagents")

        let stepDurationField = app.textFields["stepDurationField"]
        XCTAssertTrue(stepDurationField.waitForExistence(timeout: 5))
        stepDurationField.press()
        stepDurationField.typeText("15")

        app.buttons["addStepSaveButton"].press()
        XCTAssertTrue(elementContaining("Mix reagents", in: app).waitForExistence(timeout: 5))

        elementContaining("Mix reagents", in: app).press()
        app.buttons["attachReagentButton"].firstMatch.press()
        let reagentNameField = app.textFields["reagentNameField"]
        XCTAssertTrue(reagentNameField.waitForExistence(timeout: 5))
        reagentNameField.press()
        reagentNameField.typeText("NaOH")
        selectPickerOption("reagentUnitPicker", option: "mL", in: app)
        let reagentQuantityField = app.textFields["reagentQuantityField"]
        reagentQuantityField.press()
        reagentQuantityField.typeText("10")
        app.buttons["saveReagentButton"].press()
        XCTAssertTrue(elementContaining("NaOH: 10 mL", in: app).waitForExistence(timeout: 5))
        navigateBack(in: app)

        openStartSessionSheet(in: app)
        app.buttons["startSessionButton"].press()

        let addStepAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        XCTAssertTrue(addStepAnnotationButton.waitForExistence(timeout: 5))
        addStepAnnotationButton.press()
        let molarityKindButton = app.buttons["annotationKind_molarityCalculator"].firstMatch
        XCTAssertTrue(molarityKindButton.waitForExistence(timeout: 5))
        molarityKindButton.press()

        let concentrationField = app.textFields["molarityConcentrationField"]
        XCTAssertTrue(concentrationField.waitForExistence(timeout: 5))
        concentrationField.press()
        concentrationField.typeText("1")

        let volumeField = app.textFields["molarityVolumeField"]
        volumeField.press()
        volumeField.typeText("1")

        let mwField = app.textFields["molarityMolecularWeightField"]
        mwField.press()
        mwField.typeText("100")

        app.buttons["calculateMolarityButton"].press()

        let saveMolarityButton = app.buttons["saveMolarityButton"]
        XCTAssertTrue(saveMolarityButton.waitForExistence(timeout: 5))
        let calculateSucceeded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: saveMolarityButton)
        XCTAssertEqual(XCTWaiter().wait(for: [calculateSucceeded], timeout: 5), .completed, "Calculating should add a history entry, enabling Save")
        saveMolarityButton.press()
        XCTAssertTrue(elementContaining("Molarity calculator note", in: app).waitForExistence(timeout: 5), "The saved molarity calculation should appear as a local annotation row immediately, offline")

        XCTAssertTrue(addStepAnnotationButton.waitForExistence(timeout: 5))
        addStepAnnotationButton.press()
        let calculatorKindButton = app.buttons["annotationKind_calculator"].firstMatch
        XCTAssertTrue(calculatorKindButton.waitForExistence(timeout: 5))
        calculatorKindButton.press()

        let sevenButton = app.buttons["calcButton_7"]
        XCTAssertTrue(sevenButton.waitForExistence(timeout: 5))
        sevenButton.press()
        app.buttons["calcButton_+"].press()
        app.buttons["calcButton_3"].press()
        app.buttons["calcButton_="].press()

        let display = app.staticTexts["calculatorDisplay"]
        XCTAssertTrue(display.waitForExistence(timeout: 5))
        let displayText = (display.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? display.label
        XCTAssertEqual(displayText, "10", "7 + 3 should compute to 10")

        app.buttons["saveCalculatorButton"].press()
        XCTAssertTrue(elementContaining("Calculator note", in: app).waitForExistence(timeout: 5), "The saved calculator history should appear as a local annotation row immediately, offline")

        XCTAssertTrue(addStepAnnotationButton.waitForExistence(timeout: 5))
        addStepAnnotationButton.press()
        let photoKindButton = app.buttons["annotationKind_photo"].firstMatch
        XCTAssertTrue(photoKindButton.waitForExistence(timeout: 5))
        XCTAssertTrue(photoKindButton.isEnabled)
        let videoKindButton = app.buttons["annotationKind_video"].firstMatch
        XCTAssertTrue(videoKindButton.waitForExistence(timeout: 5))
        XCTAssertTrue(videoKindButton.isEnabled)

        let sketchKindButton = app.buttons["annotationKind_sketch"].firstMatch
        XCTAssertTrue(sketchKindButton.waitForExistence(timeout: 5))
        sketchKindButton.press()

        let sketchCanvas = firstExisting(app.otherElements["sketchCanvas"], app.images["sketchCanvas"])
        XCTAssertTrue(sketchCanvas.waitForExistence(timeout: 5), "The sketch canvas should be reachable from the step's \"Add Sketch…\" action")
        XCTAssertTrue(app.buttons["sketchClearButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sketchUndoButton"].waitForExistence(timeout: 5))
        let saveSketchButton = app.buttons["saveSketchButton"]
        XCTAssertTrue(saveSketchButton.waitForExistence(timeout: 5))
        XCTAssertFalse(saveSketchButton.isEnabled, "Save should stay disabled with no strokes drawn yet")

        firstExisting(app.navigationBars.buttons["Cancel"], app.buttons["Cancel"]).press()
    }

    @MainActor
    func testAudioAndVideoRecordingAnnotationsOffline() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        #if os(iOS) && !targetEnvironment(simulator)
        app.resetAuthorizationStatus(for: .microphone)
        app.resetAuthorizationStatus(for: .camera)
        #endif
        app.launch()

        addUIInterruptionMonitor(withDescription: "Microphone/Camera permission") { alert in
            let allowButton = alert.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'allow' OR label CONTAINS[c] 'ok'")).firstMatch
            guard allowButton.exists else { return false }
            allowButton.press()
            return true
        }

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText("Recording Types Test")
        app.buttons["createProtocolButton"].press()

        let protocolRow = app.staticTexts["Recording Types Test"]
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5))
        protocolRow.press()

        tapToolbarButton("addSectionButton", label: "Add Section", in: app)
        XCTAssertTrue(app.staticTexts["New Section 1"].waitForExistence(timeout: 5))

        let addStepButton = app.buttons["addStepButton"].firstMatch
        XCTAssertTrue(addStepButton.waitForExistence(timeout: 5))
        let stepField = openAddStepSheet(tapping: addStepButton, in: app)
        stepField.press()
        stepField.typeText("Record observations")
        app.buttons["addStepSaveButton"].press()
        XCTAssertTrue(elementContaining("Record observations", in: app).waitForExistence(timeout: 5))

        #if os(iOS)
        navigateBack(in: app)
        #endif
        openStartSessionSheet(in: app)
        app.buttons["startSessionButton"].press()

        let addStepAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        XCTAssertTrue(addStepAnnotationButton.waitForExistence(timeout: 5))

        addStepAnnotationButton.press()
        app.buttons["annotationKind_audio"].firstMatch.press()

        let modePicker = firstExisting(app.radioGroups["recordingModePicker"], app.segmentedControls["recordingModePicker"])
        XCTAssertTrue(modePicker.waitForExistence(timeout: 5), "The recorder should show a Mode picker, since audio/video are two modes of one function")

        tapSegment("Video", in: app)
        allowSystemPermissionAlertIfPresent()
        XCTAssertTrue(firstExisting(app.otherElements["cameraPreview"], app.images["cameraPreview"]).waitForExistence(timeout: 5), "Switching to Video mode should show the camera preview")
        tapSegment("Audio", in: app)

        #if targetEnvironment(simulator)
        app.buttons["Cancel"].firstMatch.press()
        #else
        recordTranscribeTranslateAndSave(in: app, expectedRowText: "Audio note")
        #endif

        addStepAnnotationButton.press()
        app.buttons["annotationKind_video"].firstMatch.press()
        let recordVideoButton = app.buttons["recordVideoButton"]
        XCTAssertTrue(recordVideoButton.waitForExistence(timeout: 5))
        recordVideoButton.press()

        XCTAssertTrue(modePicker.waitForExistence(timeout: 5))
        XCTAssertTrue(firstExisting(app.otherElements["cameraPreview"], app.images["cameraPreview"]).waitForExistence(timeout: 5), "Video mode should show a live camera preview")

        #if targetEnvironment(simulator)
        app.buttons["Cancel"].firstMatch.press()
        #else
        recordTranscribeTranslateAndSave(in: app, expectedRowText: "Video note")
        #endif
    }

    @MainActor
    private func recordTranscribeTranslateAndSave(in app: XCUIApplication, expectedRowText: String) {
        let startButton = app.buttons["startRecordingButton"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
        startButton.press()
        allowSystemPermissionAlertIfPresent()

        let stopButton = app.buttons["stopRecordingButton"]
        XCTAssertTrue(stopButton.waitForExistence(timeout: 5), "Tapping Start should flip the button to Stop")
        Thread.sleep(forTimeInterval: 2)
        stopButton.press()

        let saveButton = app.buttons["saveMediaAnnotationButton"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        let transcriptionSettled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: saveButton)
        XCTAssertEqual(XCTWaiter().wait(for: [transcriptionSettled], timeout: 15), .completed, "Save should become enabled once the recording (and any on-device transcription attempt) settles")
        saveButton.press()

        XCTAssertTrue(elementContaining(expectedRowText, in: app).waitForExistence(timeout: 5), "The saved \(expectedRowText) should appear as a local annotation row immediately, offline")
    }



    @MainActor
    func testSessionModeToggleAndProtocolLessSession() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        for title in ["Protocol A", "Protocol B"] {
            tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
            let titleField = app.textFields["newProtocolTitleField"]
            XCTAssertTrue(titleField.waitForExistence(timeout: 5))
            titleField.press()
            titleField.typeText(title)
            app.buttons["createProtocolButton"].press()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        }

        tapTab("Sessions", in: app)
        tapToolbarButton("newStandaloneSessionButton", label: "New Session", in: app)

        let sessionNameField = app.textFields["newSessionNameField"]
        XCTAssertTrue(sessionNameField.waitForExistence(timeout: 5))
        sessionNameField.press()
        sessionNameField.typeText("Multi-Protocol Run")

        for title in ["Protocol A", "Protocol B"] {
            let row = app.buttons["newSessionProtocolRow_\(title)"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.press()
        }
        app.buttons["createSessionButton"].press()

        let multiProtocolSessionRow = elementContaining("Multi-Protocol Run", in: app)
        if multiProtocolSessionRow.waitForExistence(timeout: 5) {
            multiProtocolSessionRow.press()
        }

        #if os(iOS)
        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        #endif
        let notesSegment = firstExisting(app.radioButtons["Notes"], app.buttons["Notes"])
        XCTAssertTrue(notesSegment.waitForExistence(timeout: 5), "A session with attached protocols should show a Protocol/Notes mode toggle")
        XCTAssertTrue(
            firstExisting(
                app.buttons["Protocol A"], app.buttons["Protocol B"], app.buttons["More"],
                app.buttons["sessionProtocolPicker"], app.otherElements["sessionProtocolPicker"], app.popUpButtons["sessionProtocolPicker"]
            ).waitForExistence(timeout: 5),
            "A session with two attached protocols should show a protocol switcher"
        )

        notesSegment.press()
        #if os(iOS)
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
        #endif
        XCTAssertTrue(app.buttons["addSessionAnnotationButton"].waitForExistence(timeout: 5), "Notes mode should show the session-level Add Annotation entry point")
        XCTAssertFalse(app.buttons["addStepAnnotationButton"].exists, "Session-level notes should never show step content while in Notes mode")

        #if os(iOS)
        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        #endif
        let protocolSegment = firstExisting(app.radioButtons["Protocol"], app.buttons["Protocol"])
        protocolSegment.press()
        #if os(iOS)
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
        #endif
        XCTAssertFalse(app.buttons["addSessionAnnotationButton"].exists, "Session notes must never show while in Protocol Mode")

        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.navigationBars.buttons.element(boundBy: 0).press()
        }
        #endif

        tapTab("Sessions", in: app)
        tapToolbarButton("newStandaloneSessionButton", label: "New Session", in: app)
        let secondSessionNameField = app.textFields["newSessionNameField"]
        XCTAssertTrue(secondSessionNameField.waitForExistence(timeout: 5))
        secondSessionNameField.press()
        secondSessionNameField.typeText("Protocol-less Run")
        app.buttons["createSessionButton"].press()

        let protocolLessSessionRow = elementContaining("Protocol-less Run", in: app)
        if protocolLessSessionRow.waitForExistence(timeout: 5) {
            protocolLessSessionRow.press()
        }

        #if os(iOS)
        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        #endif
        XCTAssertFalse(app.segmentedControls["sessionModePicker"].exists, "A protocol-less session has nothing to toggle, so no mode picker should show")
        #if os(iOS)
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
        #endif
        XCTAssertTrue(app.buttons["addSessionAnnotationButton"].waitForExistence(timeout: 5), "A protocol-less session should open directly in Notes mode")
    }


    @MainActor
    func testScrollingRealProtocolFixtureDoesNotCrash() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-seed-real-protocol"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        let protocolRow = elementContaining("Expression and purification of Rab10", in: app)
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5), "The seeded real protocol should appear")
        protocolRow.press()

        let largestSectionRow = elementContaining("Preparation of cell lysate", in: app)
        XCTAssertTrue(largestSectionRow.waitForExistence(timeout: 5), "The section-jump sidebar should list the real sections")
        largestSectionRow.press()

        let stepList = firstExisting(app.tables["stepList"], app.outlines["stepList"], app.collectionViews["stepList"], app.scrollViews["stepList"])
        XCTAssertTrue(stepList.exists, "The selected section's step list should render")

        let diagnosticShot = XCTAttachment(screenshot: app.screenshot())
        diagnosticShot.lifetime = .keepAlways
        add(diagnosticShot)

        for _ in 0..<10 {
            stepList.swipeUp(velocity: .fast)
        }
        for _ in 0..<10 {
            stepList.swipeDown(velocity: .fast)
        }
        for _ in 0..<10 {
            stepList.swipeUp(velocity: .fast)
        }

        XCTAssertEqual(app.state, .runningForeground, "The app should still be running after scrolling through the real 70-step protocol")
    }

    @MainActor
    private func selectPickerOption(_ identifier: String, option: String, in app: XCUIApplication) {
        let picker = firstExisting(app.popUpButtons[identifier], app.buttons[identifier], app.otherElements[identifier])
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "Picker \"\(identifier)\" not found")
        picker.press()

        let optionElement = firstExisting(app.buttons[option], app.staticTexts[option], app.menuItems[option])
        XCTAssertTrue(optionElement.waitForExistence(timeout: 5), "Picker option \"\(option)\" not found")
        optionElement.press()
    }

    @MainActor
    private func openAddStepSheet(tapping button: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        let durationField = app.textFields["stepDurationField"]
        var stepField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"], timeout: 0)
        for _ in 0..<3 {
            if stepField.exists && durationField.exists { break }
            if stepField.exists && !durationField.exists {
                firstExisting(app.navigationBars.buttons["Cancel"], app.buttons["Cancel"]).press()
            }
            button.press()
            stepField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"], timeout: 3)
        }
        XCTAssertTrue(stepField.exists && durationField.exists, "The Add Step sheet (not Rename Section) should be open")
        return stepField
    }

    @MainActor
    private func openStartSessionSheet(in app: XCUIApplication) {
        let startSessionButton = app.buttons["startSessionButton"]
        for _ in 0..<3 {
            if startSessionButton.exists { break }
            let strayCancel = firstExisting(app.navigationBars.buttons["Cancel"], app.buttons["Cancel"], timeout: 0)
            if strayCancel.exists {
                strayCancel.press()
            }
            tapToolbarButton("startProtocolSessionButton", label: "New Session", in: app)
            _ = startSessionButton.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(startSessionButton.exists, "\"New Session\" never opened the start-session sheet after repeated taps")
    }

    @MainActor
    func testOntologyPreloadPromptAppearsOnFirstContinueOfflineAndCanBeDismissed() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-enable-ontology-preload-prompt"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        let preloadAlert = preloadPromptDialog(in: app)
        XCTAssertTrue(preloadAlert.waitForExistence(timeout: 5), "A fresh install should offer to preload reference data once, right after first reaching the main app")
        preloadAlert.buttons["Not Now"].press()

        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(preloadAlert, timeout: 5), "Dismissing with Not Now should close the prompt")
        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        XCTAssertTrue(app.textFields["newProtocolTitleField"].waitForExistence(timeout: 5), "The app should be fully usable after dismissing the preload prompt")
    }

    @MainActor
    func testOntologyPreloadPromptCanTriggerPreload() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state", "--ui-testing-enable-ontology-preload-prompt"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        let preloadAlert = preloadPromptDialog(in: app)
        XCTAssertTrue(preloadAlert.waitForExistence(timeout: 5))
        preloadAlert.buttons.matching(identifier: "preloadOntologyDataButton").firstMatch.press()

        let overall = app.descendants(matching: .any).matching(identifier: "referenceDataOverallProgress").firstMatch
        XCTAssertTrue(overall.waitForExistence(timeout: 10), "The banner should show progress across the available data sets")
        let currentTable = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "referenceDataTableProgress_"))
            .firstMatch
        XCTAssertTrue(currentTable.waitForExistence(timeout: 10), "The active data set should show download or import progress")

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "reference-data-preload-progress"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testResumeLastViewedStepAfterReopeningSession() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        let titleField = app.textFields["newProtocolTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText("Resume Step Test")
        app.buttons["createProtocolButton"].press()

        let protocolRow = app.staticTexts["Resume Step Test"]
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 5))
        protocolRow.press()

        tapToolbarButton("addSectionButton", label: "Add Section", in: app)
        XCTAssertTrue(app.staticTexts["New Section 1"].waitForExistence(timeout: 5))

        for stepText in ["First step text", "Second step text"] {
            let addStepButton = app.buttons["addStepButton"].firstMatch
            XCTAssertTrue(addStepButton.waitForExistence(timeout: 5))
            let stepField = openAddStepSheet(tapping: addStepButton, in: app)
            stepField.press()
            stepField.typeText(stepText)
            app.buttons["addStepSaveButton"].press()
            XCTAssertTrue(addStepButton.waitForExistence(timeout: 5), "The Add Step sheet should dismiss back to the section after saving \"\(stepText)\"")
        }
        XCTAssertTrue(elementContaining("First step text", in: app).waitForExistence(timeout: 5), "The first step should be visible without scrolling, right after both steps are created")

        #if os(iOS)
        navigateBack(in: app)
        #endif
        openStartSessionSheet(in: app)
        app.buttons["startSessionButton"].press()

        XCTAssertTrue(elementContaining("First step text", in: app).waitForExistence(timeout: 5), "The session should open at the top, on the first step")
        XCTAssertTrue(app.images["lastViewedStepBookmark"].waitForExistence(timeout: 5), "The first step should be marked as last-viewed the moment it's visible on screen")

        let secondStepText = elementContaining("Second step text", in: app)
        for _ in 0..<5 {
            if secondStepText.exists && secondStepText.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(secondStepText.waitForExistence(timeout: 5), "Scrolling down should reveal the second step")

        #if os(iOS)
        navigateBack(in: app)
        navigateBack(in: app)
        #endif
        tapTab("Sessions", in: app)
        let sessionRow = elementContaining("Resume Step Test", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 5), "The session, named after its protocol, should be reachable from the Sessions tab")
        sessionRow.press()

        XCTAssertTrue(app.images["lastViewedStepBookmark"].waitForExistence(timeout: 5), "Reopening the session should mark the step the user last viewed")
        XCTAssertTrue(elementContaining("Second step text", in: app).waitForExistence(timeout: 5) && elementContaining("Second step text", in: app).isHittable, "Reopening the session should auto-scroll back to the second step without any manual scrolling")
    }

    @MainActor
    func testTranscriptionEngineAndVocabularySettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Protocols", in: app)
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        let macSettingsWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings")).firstMatch
        XCTAssertTrue(macSettingsWindow.waitForExistence(timeout: 5))
        let settingsRoot: XCUIElement = macSettingsWindow
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app)
        let settingsRoot: XCUIElement = app
        #endif

        let transcriptionLink = elementContaining("Transcription", in: app)
        XCTAssertTrue(transcriptionLink.waitForExistence(timeout: 10))
        transcriptionLink.press()

        XCTAssertTrue(
            firstExisting(
                settingsRoot.radioGroups["transcriptionEnginePicker"],
                settingsRoot.segmentedControls["transcriptionEnginePicker"],
                settingsRoot.otherElements["transcriptionEnginePicker"]
            ).waitForExistence(timeout: 5)
        )

        let whisperModelButton = settingsRoot.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@ OR identifier BEGINSWITH %@", "downloadWhisperModelButton_", "deleteWhisperModelButton_")
        ).firstMatch

        tapSegment("WhisperKit", in: app)
        XCTAssertTrue(whisperModelButton.waitForExistence(timeout: 15), "Switching to WhisperKit should reveal the model list section")

        tapSegment("Apple", in: app)
        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(whisperModelButton, timeout: 5), "Switching back to Apple should hide the WhisperKit-specific section")

        let vocabularyField = settingsRoot.textFields["newDictationTermField_global"]
        CupcakeUITestHelpers.scrollSettingsUntilHittable(vocabularyField, in: settingsRoot, app: app)
        XCTAssertTrue(vocabularyField.waitForExistence(timeout: 5))
        vocabularyField.press()
        vocabularyField.typeText("cryo-EM")
        let addVocabularyButton = settingsRoot.buttons["addDictationTermButton_global"]
        CupcakeUITestHelpers.scrollSettingsUntilHittable(addVocabularyButton, in: settingsRoot, app: app)
        addVocabularyButton.press()

        let removeVocabularyButton = settingsRoot.buttons["removeDictationTermButton_cryo-EM"].firstMatch
        XCTAssertTrue(removeVocabularyButton.waitForExistence(timeout: 5), "The added vocabulary term should appear in the list")

        CupcakeUITestHelpers.scrollSettingsUntilHittable(removeVocabularyButton, in: settingsRoot, app: app)
        removeVocabularyButton.press()
        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(removeVocabularyButton, timeout: 5), "Removing the term should take it out of the list")
    }

    @MainActor
    func testOntologyBrowserSearchesOfflineAfterImport() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"]
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 5))
        continueOfflineButton.press()

        tapTab("Protocols", in: app)
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app)
        #endif

        let ontologyDataLink = elementContaining("Offline Ontology Data", in: app)
        XCTAssertTrue(ontologyDataLink.waitForExistence(timeout: 5))
        ontologyDataLink.press()

        let tissueImportButton = app.buttons["importOntologyButton_tissue"]
        #if os(iOS)
        let ontologyList = app.collectionViews["offlineOntologyDataList"]
        XCTAssertTrue(ontologyList.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["importOntologyButton_bto"].waitForExistence(timeout: 15))
        for _ in 0..<6 where !tissueImportButton.isHittable {
            ontologyList.swipeUp()
        }
        #endif
        XCTAssertTrue(tissueImportButton.waitForExistence(timeout: 15), "The live manifest should load and show a Tissue row")
        tissueImportButton.press()
        XCTAssertTrue(elementContaining("Imported", in: app).waitForExistence(timeout: 20), "Tissue import should complete")

        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            let doneButton = app.buttons["Done"].firstMatch
            XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
            doneButton.press()
            tapToolbarButton("settingsButton", label: "Settings", in: app)
        }
        #endif

        let ontologyBrowserLink = elementContaining("Ontology Browser", in: app)
        XCTAssertTrue(ontologyBrowserLink.waitForExistence(timeout: 5))
        ontologyBrowserLink.press()

        let searchField = app.textFields["ontologyBrowserSearchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.press()
        searchField.typeText("Abdomen")

        XCTAssertTrue(elementContaining("Abdomen", in: app).waitForExistence(timeout: 10), "A real, freshly-imported tissue term should be searchable fully offline, with no network access")
    }

    private func preloadPromptDialog(in app: XCUIApplication) -> XCUIElement {
        #if os(macOS)
        return firstExisting(
            app.alerts["Preload Reference Data?"],
            app.sheets.matching(NSPredicate(format: "label == %@", "alert")).firstMatch,
            app.sheets.firstMatch
        )
        #else
        return app.alerts["Preload Reference Data?"]
        #endif
    }

    @MainActor
    private func allowSystemPermissionAlertIfPresent() {
        #if os(iOS)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<2 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 2) else { return }
            let allowButton = alert.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'allow' OR label CONTAINS[c] 'ok'")).firstMatch
            guard allowButton.exists else { return }
            allowButton.tap()
        }
        #endif
    }

    private func firstExisting(_ candidates: XCUIElement..., timeout: TimeInterval = 5) -> XCUIElement {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for candidate in candidates where candidate.waitForExistence(timeout: 0.5) {
                return candidate
            }
        } while Date() < deadline
        return candidates[0]
    }

    private func elementContaining(_ substring: String, in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", substring, substring)
        return firstExisting(app.staticTexts.matching(predicate).firstMatch, app.buttons.matching(predicate).firstMatch)
    }

    @MainActor
    private func tapTab(_ label: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        let direct = firstExisting(app.tabBars.buttons[label], app.buttons[label], app.radioButtons[label], app.cells[label], app.cells.staticTexts[label])
        if direct.waitForExistence(timeout: timeout) {
            direct.press()
            return
        }

        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: timeout), "Neither \"\(label)\" nor a \"More\" tab overflow was found")
        more.press()

        let itemInMore = firstExisting(app.staticTexts[label], app.buttons[label], app.cells[label])
        XCTAssertTrue(itemInMore.waitForExistence(timeout: timeout), "\"\(label)\" was not found inside the tab bar's More list")
        itemInMore.press()
    }

    @MainActor
    private func tapMenuItem(_ menuIdentifier: String, item label: String, in app: XCUIApplication) {
        let menuButton = firstExisting(app.buttons[menuIdentifier], app.menuButtons[menuIdentifier])
        XCTAssertTrue(menuButton.waitForExistence(timeout: 5), "\"\(menuIdentifier)\" menu button not found")
        menuButton.press()
        let menuItem = firstExisting(app.menuItems[label], app.buttons[label])
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5), "\"\(label)\" not found in the \"\(menuIdentifier)\" menu")
        menuItem.press()
    }

    @MainActor
    private func navigateBack(in app: XCUIApplication) {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            for bar in app.navigationBars.allElementsBoundByIndex.reversed() {
                let buttons = bar.buttons.allElementsBoundByIndex
                if let backButton = buttons.first(where: {
                    !$0.label.isEmpty
                        && !$0.label.localizedCaseInsensitiveContains("sidebar")
                        && !$0.label.localizedCaseInsensitiveContains("more")
                }) {
                    backButton.press()
                    return
                }
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        let macBack = firstExisting(app.buttons["chevron.backward"], app.buttons["Back"], timeout: 0)
        guard macBack.exists else { return }
        macBack.press()
    }

    private func tapSegment(_ label: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        let segment = firstExisting(app.radioButtons[label], app.buttons[label])
        XCTAssertTrue(segment.waitForExistence(timeout: timeout), "\"\(label)\" segment not found")
        segment.press()
    }

    private func selectAllAndReplace(_ field: XCUIElement, with newText: String) {
        field.press()
        for _ in 0..<5 {
            if field.value as? String == newText { return }
            let existing = (field.value as? String) ?? ""
            if !existing.isEmpty {
                field.typeKey("a", modifierFlags: .command)
                for _ in existing {
                    field.typeKey(.delete, modifierFlags: [])
                }
                for _ in existing {
                    field.typeKey(.forwardDelete, modifierFlags: [])
                }
            }
            field.typeText(newText)
            if field.value as? String == newText { return }
            field.press()
        }
        XCTAssertEqual(field.value as? String, newText, "Failed to replace field text after multiple attempts")
    }

    @MainActor
    private func tapToolbarButton(_ identifier: String, label: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        let direct = app.buttons[identifier]
        if direct.waitForExistence(timeout: timeout) {
            direct.press()
            return
        }

        let macOverflow = app.popUpButtons["more toolbar items"]
        let iPadOverflow = app.buttons["More"]
        let overflow = firstExisting(macOverflow, iPadOverflow)
        XCTAssertTrue(overflow.waitForExistence(timeout: timeout), "Neither \"\(identifier)\" nor a toolbar overflow control was found")
        overflow.press()

        let itemInOverflow = firstExisting(app.menuItems[label], app.buttons[label], app.staticTexts[label], app.cells[label])
        XCTAssertTrue(itemInOverflow.waitForExistence(timeout: timeout), "\"\(label)\" was not found inside the toolbar overflow menu")
        itemInOverflow.press()
    }
}
