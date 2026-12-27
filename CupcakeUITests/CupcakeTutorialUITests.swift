import XCTest

#if os(iOS)
import UIKit
#endif

final class CupcakeTutorialUITests: XCTestCase {
    private static let samplePhotoBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
    private static let rab10ProtocolID = "11111111-0000-4000-8000-000000000001"
    private static let rab10ProtocolTitle = "Expression and purification of Rab10 (1-181)"
    private static let overnightSectionID = "11111111-0001-4000-8000-000000000001"
    private static let phosphorylationSectionID = "11111111-0001-4000-8000-000000000002"
    private static let qualityControlSectionID = "11111111-0001-4000-8000-000000000004"
    private static let phosphorylationStep1ID = "11111111-0002-4000-8000-000000020001"
    private static let qualityControlStep1ID = "11111111-0002-4000-8000-000000040001"
    private static let sizeExclusionSectionID = "11111111-0001-4000-8000-000000000007"
    private static let sizeExclusionStep2ID = "11111111-0002-4000-8000-000000070002"
    private static let hisMst3StepReagentID = "22222222-0002-4000-8000-000000000005"
    private static let timedStepID = "11111111-0002-4000-8000-000000010002"
    private static let seededSessionName = "Rab10 Prep, Batch 12"
    private static let seededProjectID = "44444444-0000-4000-8000-000000000001"
    private static let seededProjectName = "Rab10 Structural Studies"
    private static let userProtocolTitle = "User Bench Protocol"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testRunASessionTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)

        let startButton = app.buttons["tutorialStartButton_run-a-session"].firstMatch
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
        startButton.press()

        XCTAssertTrue(app.otherElements["tutorialNotebookBanner"].waitForExistence(timeout: 10) || elementContaining("Tutorial notebook:", in: app).waitForExistence(timeout: 10))

        let rab10Row = firstExisting(
            app.staticTexts["protocol.row.\(Self.rab10ProtocolID)"].firstMatch,
            app.buttons["protocol.row.\(Self.rab10ProtocolID)"].firstMatch
        )
        XCTAssertTrue(rab10Row.waitForExistence(timeout: 10))
        rab10Row.press()

        XCTAssertTrue(waitForStepTitle("Start a new session", in: app))
        attachScreenshot(named: "toolbar-anchor-protocol-startSession", in: app)

        tapToolbarButton("startProtocolSessionButton", label: "New Session", in: app)
        let confirmStartSession = app.buttons["startSessionButton"].firstMatch
        XCTAssertTrue(confirmStartSession.waitForExistence(timeout: 5))
        confirmStartSession.press()

        XCTAssertTrue(waitForStepTitle("Add a text note", in: app))
        let addAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        XCTAssertTrue(addAnnotationButton.waitForExistence(timeout: 10))
        addAnnotationButton.press()

        let textKindButton = app.buttons["annotationKind_text"].firstMatch
        XCTAssertTrue(textKindButton.waitForExistence(timeout: 5))
        textKindButton.press()

        let noteField = firstExisting(app.textViews["noteTextField"], app.textFields["noteTextField"])
        XCTAssertTrue(noteField.waitForExistence(timeout: 5))
        noteField.press()
        noteField.typeText("Overnight culture inoculated.")
        app.buttons["saveNoteButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Attach a photo", in: app))
        XCTAssertTrue(addAnnotationButton.waitForExistence(timeout: 5))
        addAnnotationButton.press()

        let photoKindButton = app.buttons["annotationKind_photo"].firstMatch
        XCTAssertTrue(photoKindButton.waitForExistence(timeout: 5))
        photoKindButton.press()

        let choosePhotoButton = app.buttons["addPhotoButton"].firstMatch
        XCTAssertTrue(choosePhotoButton.waitForExistence(timeout: 5))
        choosePhotoButton.press()

        XCTAssertTrue(waitForStepTitle("Start the step timer", in: app))
        let startTimerButton = app.buttons["startStepTimerButton_\(Self.timedStepID)"].firstMatch
        scrollUntilHittable(startTimerButton, in: app)
        XCTAssertTrue(startTimerButton.waitForExistence(timeout: 5))
        startTimerButton.press()

        XCTAssertTrue(waitForStepTitle("Pause the step timer", in: app))
        let stopTimerButton = app.buttons["stopStepTimerButton_\(Self.timedStepID)"].firstMatch
        scrollUntilHittable(stopTimerButton, in: app)
        XCTAssertTrue(stopTimerButton.waitForExistence(timeout: 5))
        stopTimerButton.press()

        XCTAssertTrue(waitForStepTitle("Inspect an in-progress session", in: app))
        ensureTabBarVisible(in: app)
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        let seededSessionRow = elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(seededSessionRow.waitForExistence(timeout: 10))
        seededSessionRow.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "run-a-session", in: app)
    }

    @MainActor
    func testUseAReagentTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)

        startTutorial("use-a-reagent", in: app)

        XCTAssertTrue(waitForStepTitle("Open storage", in: app))
        tapTab("tab_Inventory", fallbackLabel: "Inventory", in: app)

        XCTAssertTrue(waitForStepTitle("Open -20°C Freezer", in: app))
        let freezerRow = firstExisting(
            app.buttons["storageLocationRow_-20°C Freezer"].firstMatch,
            elementContaining("-20°C Freezer", in: app)
        )
        XCTAssertTrue(freezerRow.waitForExistence(timeout: 10))
        freezerRow.press()

        XCTAssertTrue(waitForStepTitle("Open Kanamycin Monosulphate", in: app))
        let kanamycinRow = firstExisting(
            app.buttons["storedReagentRow_Kanamycin Monosulphate"].firstMatch,
            elementContaining("Kanamycin Monosulphate", in: app)
        )
        XCTAssertTrue(kanamycinRow.waitForExistence(timeout: 10))
        kanamycinRow.press()

        XCTAssertTrue(waitForStepTitle("Record a Reserve action", in: app))
        attachScreenshot(named: "toolbar-anchor-reagent-recordAction", in: app)

        tapToolbarButton("recordActionButton", label: "Record Action", in: app)
        tapSegment("Reserve", in: app)

        let quantityField = app.textFields["reagentActionQuantityField"].firstMatch
        XCTAssertTrue(quantityField.waitForExistence(timeout: 5))
        quantityField.press()
        quantityField.typeText("2")
        app.buttons["saveReagentActionButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("See where it is used in the protocol", in: app))
        ensureTabBarVisible(in: app)
        tapTab("tab_Protocols", fallbackLabel: "Protocols", in: app)

        let rab10Row = firstExisting(
            app.staticTexts["protocol.row.\(Self.rab10ProtocolID)"].firstMatch,
            app.buttons["protocol.row.\(Self.rab10ProtocolID)"].firstMatch
        )
        XCTAssertTrue(rab10Row.waitForExistence(timeout: 10))
        rab10Row.press()

        if !waitForCompletionDialog(in: app, timeout: 3) {
            let sectionRow = firstExisting(
                app.buttons["sectionRow_\(Self.overnightSectionID)"].firstMatch,
                elementContaining("Overnight culture", in: app)
            )
            XCTAssertTrue(sectionRow.waitForExistence(timeout: 5))
            sectionRow.press()
        }

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "use-a-reagent", in: app)
    }

    @MainActor
    func testProjectAndJobTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)

        startTutorial("project-and-job", in: app)

        completeProjectAndJobSteps(captureAnchors: true, in: app)

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "project-and-job", in: app)
    }

    @MainActor
    func testOpenSourceLicensesListedInHelp() throws {
        let app = launchInUserOfflineNotebook()
        let settingsRoot = openHelpFromSettings(in: app)

        let licensesButton = firstExisting(
            settingsRoot.buttons["openSourceLicensesButton"].firstMatch,
            settingsRoot.cells["openSourceLicensesButton"].firstMatch,
            settingsRoot.otherElements["openSourceLicensesButton"].firstMatch
        )
        scrollSettingsUntilHittable(licensesButton, in: settingsRoot, app: app)
        XCTAssertTrue(licensesButton.waitForExistence(timeout: 10))
        licensesButton.press()

        let whisperKitRow = firstExisting(
            settingsRoot.buttons["openSourceLicenseRow_https://github.com/yangzichao/argmax-oss-swift"].firstMatch,
            settingsRoot.cells["openSourceLicenseRow_https://github.com/yangzichao/argmax-oss-swift"].firstMatch,
            elementContaining("WhisperKit", in: settingsRoot)
        )
        XCTAssertTrue(whisperKitRow.waitForExistence(timeout: 10))
        XCTAssertTrue(elementContaining("sherpa-onnx", in: settingsRoot).exists)
        XCTAssertTrue(elementContaining("ONNX Runtime", in: settingsRoot).exists)
        attachScreenshot(named: "open-source-licenses", window: settingsRoot, in: app)
        whisperKitRow.press()

        XCTAssertTrue(elementContaining("Permission is hereby granted", in: settingsRoot).waitForExistence(timeout: 10))
        attachScreenshot(named: "open-source-license-detail", window: settingsRoot, in: app)
    }

    @MainActor
    func testEditAProtocolTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("edit-a-protocol", in: app)

        XCTAssertTrue(waitForStepTitle("Open the Rab10 protocol", in: app))
        let rab10Row = firstExisting(
            app.staticTexts["protocol.row.\(Self.rab10ProtocolID)"].firstMatch,
            app.buttons["protocol.row.\(Self.rab10ProtocolID)"].firstMatch
        )
        XCTAssertTrue(rab10Row.waitForExistence(timeout: 10))
        rab10Row.press()

        XCTAssertTrue(waitForStepTitle("Rename a section", in: app))
        let sectionRow = firstExisting(
            app.buttons["sectionRow_\(Self.sizeExclusionSectionID.uppercased())"].firstMatch,
            app.staticTexts["sectionRow_\(Self.sizeExclusionSectionID.uppercased())"].firstMatch
        )
        scrollUntilHittable(sectionRow, in: app)
        XCTAssertTrue(sectionRow.waitForExistence(timeout: 10))
        sectionRow.press()

        let renameButton = app.buttons["renameSectionButton"].firstMatch
        scrollUntilHittable(renameButton, in: app)
        XCTAssertTrue(renameButton.waitForExistence(timeout: 10))
        renameButton.press()
        let nameField = firstExisting(app.textFields["addTextSheetField"], app.textViews["addTextSheetField"])
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        replaceText(in: nameField, with: "Monomer isolation", app: app)
        app.buttons["addTextSheetSaveButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Time the column run", in: app))
        let stepRow = firstExisting(
            app.buttons["stepRow_\(Self.sizeExclusionStep2ID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("Apply the digested Rab10 sample", in: app)
        )
        scrollUpUntilHittable(stepRow, in: app)
        XCTAssertTrue(stepRow.waitForExistence(timeout: 10))
        stepRow.press()

        let editStepButton = app.buttons["editStepButton"].firstMatch
        XCTAssertTrue(editStepButton.waitForExistence(timeout: 10))
        editStepButton.press()
        let durationField = app.textFields["stepDurationField"].firstMatch
        XCTAssertTrue(durationField.waitForExistence(timeout: 10))
        replaceText(in: durationField, with: "90", app: app)
        app.buttons["addStepSaveButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("How edits are saved", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "edit-a-protocol", in: app)
    }

    @MainActor
    func testTemplateReagentsTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)

        startTutorial("template-reagents", in: app)

        XCTAssertTrue(waitForStepTitle("Open the Rab10 protocol", in: app))
        let rab10Row = firstExisting(
            app.staticTexts["protocol.row.\(Self.rab10ProtocolID)"].firstMatch,
            app.buttons["protocol.row.\(Self.rab10ProtocolID)"].firstMatch
        )
        XCTAssertTrue(rab10Row.waitForExistence(timeout: 10))
        rab10Row.press()

        XCTAssertTrue(waitForStepTitle("Open the Phosphorylation section", in: app))
        let phosSection = firstExisting(
            app.buttons["sectionRow_\(Self.phosphorylationSectionID.uppercased())"].firstMatch,
            app.staticTexts["sectionRow_\(Self.phosphorylationSectionID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("Phosphorylation", in: app)
        )
        XCTAssertTrue(phosSection.waitForExistence(timeout: 10))
        phosSection.press()

        XCTAssertTrue(waitForStepTitle("Scale a reaction reagent", in: app))
        attachScreenshot(named: "tutorial-template-reagents", in: app)
        let phosStep = firstExisting(
            app.buttons["stepRow_\(Self.phosphorylationStep1ID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("His-MST3 protein", in: app)
        )
        XCTAssertTrue(phosStep.waitForExistence(timeout: 10))
        phosStep.press()

        let hisMst3Button = firstExisting(
            app.buttons["editReagentButton_\(Self.hisMst3StepReagentID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("His-MST3 protein: 4", in: app)
        )
        scrollUntilHittable(hisMst3Button, in: app)
        XCTAssertTrue(hisMst3Button.waitForExistence(timeout: 10))
        hisMst3Button.press()

        let factorField = app.textFields["editReagentScalableFactorField"].firstMatch
        XCTAssertTrue(factorField.waitForExistence(timeout: 5))
        replaceText(in: factorField, with: "2", app: app)
        app.buttons["saveEditReagentButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Attach a reagent to Quality control", in: app))
        XCTAssertTrue(elementContainingExcludingTutorialCard("8 mg", in: app).waitForExistence(timeout: 5))

        navigateBack(in: app)
        let qcSection = firstExisting(
            app.buttons["sectionRow_\(Self.qualityControlSectionID.uppercased())"].firstMatch,
            app.staticTexts["sectionRow_\(Self.qualityControlSectionID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("Quality control", in: app),
            timeout: 2
        )
        if !qcSection.exists {
            navigateBack(in: app)
        }
        let resolvedQcSection = firstExisting(
            app.buttons["sectionRow_\(Self.qualityControlSectionID.uppercased())"].firstMatch,
            app.staticTexts["sectionRow_\(Self.qualityControlSectionID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("Quality control", in: app)
        )
        XCTAssertTrue(resolvedQcSection.waitForExistence(timeout: 10))
        resolvedQcSection.press()

        let qcStep = firstExisting(
            app.buttons["stepRow_\(Self.qualityControlStep1ID.uppercased())"].firstMatch,
            elementContainingExcludingTutorialCard("Instant Blue", in: app)
        )
        XCTAssertTrue(qcStep.waitForExistence(timeout: 10))
        qcStep.press()

        let attachButton = app.buttons["attachReagentButton"].firstMatch
        scrollUntilHittable(attachButton, in: app)
        XCTAssertTrue(attachButton.waitForExistence(timeout: 10))
        attachButton.press()

        let nameField = app.textFields["reagentNameField"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.press()
        nameField.typeText("Instant Blue")

        let unitPicker = firstExisting(
            app.popUpButtons["reagentUnitPicker"].firstMatch,
            app.buttons["reagentUnitPicker"].firstMatch
        )
        XCTAssertTrue(unitPicker.waitForExistence(timeout: 5))
        unitPicker.press()
        let mlOption = firstExisting(
            app.menuItems["mL"].firstMatch,
            app.buttons["mL"].firstMatch,
            app.staticTexts["mL"].firstMatch
        )
        XCTAssertTrue(mlOption.waitForExistence(timeout: 5))
        mlOption.press()

        let qtyField = app.textFields["reagentQuantityField"].firstMatch
        XCTAssertTrue(qtyField.waitForExistence(timeout: 5))
        qtyField.press()
        qtyField.typeText("20")
        app.buttons["saveReagentButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Insert a dynamic reagent token", in: app))
        tapToolbarButton("editStepButton", label: "Edit Step", in: app)

        let insertTokenButton = app.buttons["insertReagentTokenButton"].firstMatch
        XCTAssertTrue(insertTokenButton.waitForExistence(timeout: 10))
        insertTokenButton.press()

        let quantityOption = app.buttons["reagentTokenOption_Quantity"].firstMatch
        XCTAssertTrue(quantityOption.waitForExistence(timeout: 5))
        quantityOption.press()

        let saveStepButton = app.buttons["addStepSaveButton"].firstMatch
        XCTAssertTrue(saveStepButton.waitForExistence(timeout: 5))
        saveStepButton.press()

        XCTAssertTrue(waitForStepTitle("Dynamic badges across Cupcake", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "template-reagents", in: app)
    }

    @MainActor
    func testAuthorAProtocolTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("author-a-protocol", in: app)

        XCTAssertTrue(waitForStepTitle("Create a new protocol", in: app))
        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        let titleField = app.textFields["newProtocolTitleField"].firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText("Buffer Preparation")
        app.buttons["createProtocolButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Add a section", in: app))
        let newProtoRow = elementContainingExcludingTutorialCard("Buffer Preparation", in: app)
        XCTAssertTrue(newProtoRow.waitForExistence(timeout: 10))
        newProtoRow.press()

        tapToolbarButton("addSectionButton", label: "Add Section", in: app)
        XCTAssertTrue(waitForStepTitle("Add a timed step", in: app))

        let addStepButton = app.buttons["addStepButton"].firstMatch
        if !addStepButton.waitForExistence(timeout: 2) {
            let newSectionRow = elementContainingExcludingTutorialCard("New Section 1", in: app)
            XCTAssertTrue(newSectionRow.waitForExistence(timeout: 5))
            newSectionRow.press()
        }
        XCTAssertTrue(addStepButton.waitForExistence(timeout: 5))
        addStepButton.press()

        let stepDescField = firstExisting(app.textViews["stepDescriptionField"], app.textFields["stepDescriptionField"])
        XCTAssertTrue(stepDescField.waitForExistence(timeout: 5))
        stepDescField.press()
        stepDescField.typeText("Dissolve Tris in water")

        let durationField = app.textFields["stepDurationField"].firstMatch
        XCTAssertTrue(durationField.waitForExistence(timeout: 5))
        durationField.press()
        durationField.typeText("15")
        app.buttons["addStepSaveButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Attach a reagent to the step", in: app))
        let newStepRow = elementContainingExcludingTutorialCard("Dissolve Tris in water", in: app)
        XCTAssertTrue(newStepRow.waitForExistence(timeout: 10))
        newStepRow.press()

        let attachButton = app.buttons["attachReagentButton"].firstMatch
        scrollUntilHittable(attachButton, in: app)
        XCTAssertTrue(attachButton.waitForExistence(timeout: 10))
        attachButton.press()

        let nameField = app.textFields["reagentNameField"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.press()
        nameField.typeText("Tris")

        let unitPicker = firstExisting(
            app.popUpButtons["reagentUnitPicker"].firstMatch,
            app.buttons["reagentUnitPicker"].firstMatch
        )
        XCTAssertTrue(unitPicker.waitForExistence(timeout: 5))
        unitPicker.press()
        let gOption = firstExisting(
            app.menuItems["g"].firstMatch,
            app.buttons["g"].firstMatch,
            app.staticTexts["g"].firstMatch
        )
        XCTAssertTrue(gOption.waitForExistence(timeout: 5))
        gOption.press()

        let qtyField = app.textFields["reagentQuantityField"].firstMatch
        XCTAssertTrue(qtyField.waitForExistence(timeout: 5))
        qtyField.press()
        qtyField.typeText("12")
        app.buttons["saveReagentButton"].firstMatch.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "author-a-protocol", in: app)
    }

    @MainActor
    func testBenchModeTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("bench-mode", in: app)

        XCTAssertTrue(waitForStepTitle("Open Rab10 Prep, Batch 12", in: app))
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        let seededSessionRow = elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(seededSessionRow.waitForExistence(timeout: 10))
        seededSessionRow.press()

        XCTAssertTrue(waitForStepTitle("Open Bench Mode", in: app))
        tapToolbarButton("openBenchModeButton", label: "Bench Mode", in: app)

        XCTAssertTrue(waitForStepTitle("Log a note by command", in: app))
        let commandField = app.textFields["benchCommandTextField"].firstMatch
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        commandField.press()
        commandField.typeText("note Culture looks clear")
        app.buttons["benchRunCommandButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Advance and start the timer", in: app))
        let nextStepButton = app.buttons["benchNextStepButton"].firstMatch
        XCTAssertTrue(nextStepButton.waitForExistence(timeout: 5))
        nextStepButton.press()

        let startTimerButton = app.buttons["startStepTimerButton_\(Self.timedStepID)"].firstMatch
        XCTAssertTrue(startTimerButton.waitForExistence(timeout: 5))
        startTimerButton.press()

        XCTAssertTrue(waitForStepTitle("Sensors, OCR, and wearables", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "bench-mode", in: app)
    }

    @MainActor
    func testLabAnnotationsTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("lab-annotations", in: app)

        XCTAssertTrue(waitForStepTitle("Open Rab10 Prep, Batch 12", in: app))
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        let seededSessionRow = elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(seededSessionRow.waitForExistence(timeout: 10))
        seededSessionRow.press()

        XCTAssertTrue(waitForStepTitle("Save a Calculator annotation", in: app))
        let addAnnotationButton = app.buttons["addStepAnnotationButton"].firstMatch
        XCTAssertTrue(addAnnotationButton.waitForExistence(timeout: 10))
        addAnnotationButton.press()

        let calcKind = app.buttons["annotationKind_calculator"].firstMatch
        XCTAssertTrue(calcKind.waitForExistence(timeout: 5))
        calcKind.press()

        app.buttons["calcButton_3"].firstMatch.press()
        app.buttons["calcButton_×"].firstMatch.press()
        app.buttons["calcButton_2"].firstMatch.press()
        app.buttons["calcButton_="].firstMatch.press()
        app.buttons["saveCalculatorButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Save a Molarity calculation", in: app))
        XCTAssertTrue(addAnnotationButton.waitForExistence(timeout: 5))
        addAnnotationButton.press()

        let molarityKind = app.buttons["annotationKind_molarityCalculator"].firstMatch
        XCTAssertTrue(molarityKind.waitForExistence(timeout: 5))
        molarityKind.press()

        let concField = app.textFields["molarityConcentrationField"].firstMatch
        XCTAssertTrue(concField.waitForExistence(timeout: 5))
        concField.press()
        concField.typeText("50")

        let volField = app.textFields["molarityVolumeField"].firstMatch
        volField.press()
        volField.typeText("100")

        let mwField = app.textFields["molarityMolecularWeightField"].firstMatch
        mwField.press()
        mwField.typeText("121.14")

        app.buttons["calculateMolarityButton"].firstMatch.press()
        app.buttons["saveMolarityButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Scratch a note for the audit trail", in: app))
        let seededNote = elementContainingExcludingTutorialCard("Inoculated 300 mL", in: app)
        scrollUntilHittable(seededNote, in: app)
        XCTAssertTrue(seededNote.waitForExistence(timeout: 10))
        #if os(macOS)
        seededNote.rightClick()
        let scratchItem = firstExisting(
            app.menuItems["Scratch"].firstMatch,
            app.buttons["scratchStepAnnotationMenuButton"].firstMatch
        )
        XCTAssertTrue(scratchItem.waitForExistence(timeout: 5))
        scratchItem.press()
        #else
        seededNote.swipeLeft()
        let scratchButton = firstExisting(
            app.buttons["scratchStepAnnotationButton"].firstMatch,
            app.buttons["Scratch"].firstMatch
        )
        XCTAssertTrue(scratchButton.waitForExistence(timeout: 5))
        scratchButton.press()
        #endif

        XCTAssertTrue(waitForStepTitle("Complete experimental records", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "lab-annotations", in: app)
    }

    @MainActor
    func testScanAReagentTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("scan-a-reagent", in: app)

        XCTAssertTrue(waitForStepTitle("Open storage", in: app))
        tapTab("tab_Inventory", fallbackLabel: "Inventory", in: app)

        XCTAssertTrue(waitForStepTitle("Scan a labelled bottle", in: app))
        scanSimulatedLabel("CUP-KAN-0001", in: app)

        XCTAssertTrue(waitForStepTitle("Search by barcode", in: app))
        let nextButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        nextButton.press()

        XCTAssertTrue(waitForStepTitle("Link a new label", in: app))
        navigateBack(in: app)
        scanSimulatedLabel(TutorialLabels.unlinked, in: app)
        let bindButton = app.buttons["Bind to Existing Reagent"].firstMatch
        XCTAssertTrue(bindButton.waitForExistence(timeout: 10))
        bindButton.press()
        let bindSearch = firstExisting(app.textFields["bindBarcodeSearchField"].firstMatch, app.searchFields["bindBarcodeSearchField"].firstMatch)
        XCTAssertTrue(bindSearch.waitForExistence(timeout: 10))
        bindSearch.press()
        bindSearch.typeText("SOC")
        let socRow = app.buttons["bindBarcodeRow_SOC Medium"].firstMatch
        XCTAssertTrue(socRow.waitForExistence(timeout: 10))
        socRow.press()

        XCTAssertTrue(waitForStepTitle("Scanning many bottles", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "scan-a-reagent", in: app)
    }

    @MainActor
    func testBackUpYourNotebookTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("back-up-your-notebook", in: app)

        XCTAssertTrue(waitForStepTitle("Where backups live", in: app))
        let settingsRoot = openSettingsSection("backup", label: "Backup & Restore", in: app)

        XCTAssertTrue(waitForStepTitle("Export an encrypted backup", in: app))
        let exportButton = settingsRoot.buttons["exportBackupButton"].firstMatch
        XCTAssertTrue(exportButton.waitForExistence(timeout: 10))
        XCTAssertTrue(exportButton.isEnabled)
        exportButton.press()
        for identifier in ["exportPassphraseField", "exportConfirmPassphraseField"] {
            let field = firstExisting(
                app.secureTextFields[identifier].firstMatch,
                app.textFields[identifier].firstMatch
            )
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.press()
            field.typeText("tutorial-pass")
        }
        let createButton = app.buttons["beginExportBackupButton"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 5))
        createButton.press()
        let doneButton = app.buttons["exportBackupDoneButton"].firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 10))
        XCTAssertTrue(elementContaining("Simulated in tutorial", in: app).exists)
        doneButton.press()

        XCTAssertTrue(waitForStepTitle("Keep the passphrase safe", in: app))
        let nextButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        nextButton.press()

        XCTAssertTrue(waitForStepTitle("Restoring a backup", in: app))
        closeSettings(in: app)
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "back-up-your-notebook", in: app)
    }

    private enum TutorialLabels {
        static let unlinked = "CUP-NEW-0001"
    }

    @MainActor
    private func scanSimulatedLabel(_ barcode: String, in app: XCUIApplication) {
        let scanMenu = firstExisting(
            app.menuButtons["scanStorageBarcodeButton"].firstMatch,
            app.popUpButtons["scanStorageBarcodeButton"].firstMatch,
            app.buttons["scanStorageBarcodeButton"].firstMatch
        )
        XCTAssertTrue(scanMenu.waitForExistence(timeout: 10))
        scanMenu.press()
        let singleScan = firstExisting(
            app.menuItems["scanStorageBarcodeMenuItem"].firstMatch,
            app.buttons["scanStorageBarcodeMenuItem"].firstMatch,
            app.menuItems["Scan Single Barcode"].firstMatch,
            app.buttons["Scan Single Barcode"].firstMatch
        )
        XCTAssertTrue(singleScan.waitForExistence(timeout: 5))
        singleScan.press()
        let label = app.buttons["tutorialSimulatedLabel_\(barcode)"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        label.press()
    }

    @MainActor
    func testManageInventoryTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("manage-inventory", in: app)

        XCTAssertTrue(waitForStepTitle("Open storage", in: app))
        tapTab("tab_Inventory", fallbackLabel: "Inventory", in: app)

        XCTAssertTrue(waitForStepTitle("Open Cold Room Shelf A", in: app))
        let shelfRow = firstExisting(
            app.buttons["storageLocationRow_Cold Room Shelf A"].firstMatch,
            elementContainingExcludingTutorialCard("Cold Room Shelf A", in: app)
        )
        XCTAssertTrue(shelfRow.waitForExistence(timeout: 10))
        shelfRow.press()

        XCTAssertTrue(waitForStepTitle("Add a new stored reagent", in: app))
        let addMenu = firstExisting(
            app.menuButtons["storageAddMenu"].firstMatch,
            app.popUpButtons["storageAddMenu"].firstMatch,
            app.buttons["storageAddMenu"].firstMatch
        )
        XCTAssertTrue(addMenu.waitForExistence(timeout: 5))
        addMenu.press()
        let addReagentItem = firstExisting(
            app.menuItems["Add Reagent"].firstMatch,
            app.buttons["addStoredReagentButton"].firstMatch,
            app.buttons["Add Reagent"].firstMatch
        )
        XCTAssertTrue(addReagentItem.waitForExistence(timeout: 5))
        addReagentItem.press()

        let nameField = app.textFields["newStoredReagentNameField"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.press()
        nameField.typeText("Imidazole")

        let unitPicker = firstExisting(
            app.popUpButtons["newStoredReagentUnitPicker"].firstMatch,
            app.buttons["newStoredReagentUnitPicker"].firstMatch
        )
        XCTAssertTrue(unitPicker.waitForExistence(timeout: 5))
        unitPicker.press()
        let gOption = firstExisting(
            app.menuItems["g"].firstMatch,
            app.buttons["g"].firstMatch,
            app.staticTexts["g"].firstMatch
        )
        XCTAssertTrue(gOption.waitForExistence(timeout: 5))
        gOption.press()

        let qtyField = app.textFields["newStoredReagentQuantityField"].firstMatch
        XCTAssertTrue(qtyField.waitForExistence(timeout: 5))
        qtyField.press()
        qtyField.typeText("250")
        app.buttons["saveStoredReagentButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Open LB Broth Medium", in: app))
        let lbRow = firstExisting(
            app.buttons["storedReagentRow_LB Broth Medium"].firstMatch,
            elementContainingExcludingTutorialCard("LB Broth Medium", in: app)
        )
        scrollUntilHittable(lbRow, in: app)
        XCTAssertTrue(lbRow.waitForExistence(timeout: 10))
        lbRow.press()

        XCTAssertTrue(waitForStepTitle("Record an Add restock action", in: app))
        tapToolbarButton("recordActionButton", label: "Record Action", in: app)
        tapSegment("Add", in: app)

        let actionQtyField = app.textFields["reagentActionQuantityField"].firstMatch
        XCTAssertTrue(actionQtyField.waitForExistence(timeout: 5))
        actionQtyField.press()
        actionQtyField.typeText("100")
        app.buttons["saveReagentActionButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Barcodes, QR labels, and alerts", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "manage-inventory", in: app)
    }

    @MainActor
    func testBenchModeCommandsTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("bench-mode-commands", in: app)

        XCTAssertTrue(waitForStepTitle("Open Rab10 Prep, Batch 12", in: app))
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        let seededSessionRow = elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(seededSessionRow.waitForExistence(timeout: 10))
        seededSessionRow.press()

        XCTAssertTrue(waitForStepTitle("Open Bench Mode", in: app))
        tapToolbarButton("openBenchModeButton", label: "Bench Mode", in: app)

        XCTAssertTrue(waitForStepTitle("Log a measurement to Bench Values", in: app))
        runBenchCommandAndConfirm("set pH to 7.4", in: app)

        XCTAssertTrue(waitForStepTitle("Reserve reagent stock by command", in: app))
        runBenchCommandAndConfirm("reserve 10 mL LB Broth", in: app)

        XCTAssertTrue(waitForStepTitle("Log a protocol variation", in: app))
        runBenchCommandAndConfirm("variation Incubated at 30 C", in: app)

        XCTAssertTrue(waitForStepTitle("Undo, wake word, and narration", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "bench-mode-commands", in: app)
    }

    @MainActor
    func testFindYourWayAroundTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("find-your-way-around", in: app)

        XCTAssertTrue(waitForStepTitle("Welcome to the practice notebook", in: app))
        let nextButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        nextButton.press()

        XCTAssertTrue(waitForStepTitle("Open Sessions", in: app))
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        XCTAssertTrue(waitForStepTitle("Open storage", in: app))
        tapTab("tab_Inventory", fallbackLabel: "Inventory", in: app)

        XCTAssertTrue(waitForStepTitle("Open Jobs", in: app))
        tapTab("tab_Jobs", fallbackLabel: "Jobs", in: app)

        XCTAssertTrue(waitForStepTitle("Back to Protocols", in: app))
        tapTab("tab_Protocols", fallbackLabel: "Protocols", in: app)

        XCTAssertTrue(waitForStepTitle("Settings and Help", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "find-your-way-around", in: app)
    }

    @MainActor
    func testDescribeJobSamplesTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("describe-job-samples", in: app)

        XCTAssertTrue(waitForStepTitle("Open Jobs", in: app))
        tapTab("tab_Jobs", fallbackLabel: "Jobs", in: app)

        XCTAssertTrue(waitForStepTitle("Open QC Metadata Review", in: app))
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_QC Metadata Review").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 10))
        jobRow.press()

        XCTAssertTrue(waitForStepTitle("Fill in the organism", in: app))
        let openEditorButton = app.buttons["openMetadataEditorButton"].firstMatch
        scrollUntilHittable(openEditorButton, in: app)
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 10))
        openEditorButton.press()

        #if os(macOS)
        let tableWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-table-detail", "Metadata Table")).firstMatch
        XCTAssertTrue(tableWindow.waitForExistence(timeout: 10))
        let groupedSegment = firstExisting(
            tableWindow.radioGroups["metadataTableViewModePicker"].radioButtons["Grouped"],
            tableWindow.buttons["Grouped"]
        )
        if groupedSegment.waitForExistence(timeout: 5) {
            groupedSegment.press()
        }
        let organismRow = tableWindow.buttons["metadataTableListRow_characteristics[organism]"].firstMatch
        #else
        if UIDevice.current.userInterfaceIdiom == .pad {
            let groupedSegment = firstExisting(
                app.segmentedControls["metadataTableViewModePicker"].buttons["Grouped"],
                app.buttons["Grouped"]
            )
            if groupedSegment.waitForExistence(timeout: 5) {
                groupedSegment.press()
            }
        }
        let organismRow = app.buttons["metadataTableListRow_characteristics[organism]"].firstMatch
        scrollUntilHittable(organismRow, in: app)
        #endif
        XCTAssertTrue(organismRow.waitForExistence(timeout: 10))
        organismRow.press()

        #if os(macOS)
        let editor = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-value-editor", "Edit Value")).firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        #else
        let editor: XCUIElement = app
        #endif
        let valueField = firstExisting(editor.textFields["metadataValueField"], editor.textViews["metadataValueField"])
        XCTAssertTrue(valueField.waitForExistence(timeout: 10))
        valueField.press()
        valueField.typeText("Homo sapiens")
        saveMetadataValue(in: editor, app: app)

        #if os(macOS)
        let closeTableButton = tableWindow.buttons["_XCUI:CloseWindow"]
        if closeTableButton.waitForExistence(timeout: 5) {
            closeTableButton.click()
        }
        #else
        if UIDevice.current.userInterfaceIdiom == .pad {
            let doneButton = app.descendants(matching: .any).matching(identifier: "doneButton_metadata-table-detail").firstMatch
            if doneButton.waitForExistence(timeout: 5) {
                doneButton.press()
            }
        }
        #endif

        XCTAssertTrue(waitForStepTitle("Favourites and SDRF export", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "describe-job-samples", in: app)
    }

    #if os(macOS)
    @MainActor
    func testMacMetadataEditorMenuShortcutsReachGrid() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("describe-job-samples", in: app)

        XCTAssertTrue(waitForStepTitle("Open Jobs", in: app))
        tapTab("tab_Jobs", fallbackLabel: "Jobs", in: app)

        XCTAssertTrue(waitForStepTitle("Open QC Metadata Review", in: app))
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_QC Metadata Review").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 10))
        jobRow.press()

        let openEditorButton = app.buttons["openMetadataEditorButton"].firstMatch
        scrollUntilHittable(openEditorButton, in: app)
        XCTAssertTrue(openEditorButton.waitForExistence(timeout: 10))
        openEditorButton.press()

        let tableWindow = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-table-detail", "Metadata Table")).firstMatch
        XCTAssertTrue(tableWindow.waitForExistence(timeout: 10))

        let gridSegment = firstExisting(
            tableWindow.radioGroups["metadataTableViewModePicker"].radioButtons["Grid"],
            tableWindow.buttons["Grid"]
        )
        if gridSegment.waitForExistence(timeout: 5) {
            gridSegment.press()
        }

        let sampleHeader = tableWindow.staticTexts["metadataGridSampleColumnHeader"].firstMatch
        XCTAssertTrue(sampleHeader.waitForExistence(timeout: 10))
        let verticalScroll = tableWindow.scrollViews["metadataEditorGridView"].firstMatch
        XCTAssertTrue(verticalScroll.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(
            sampleHeader.frame.maxY,
            verticalScroll.frame.minY + 4,
            "Expected pinned header (\(sampleHeader.frame)) to sit above vertical scroll view (\(verticalScroll.frame))"
        )

        app.typeKey("c", modifierFlags: .command)
        let statusLabel = tableWindow.staticTexts["spreadsheetStatusLabel"].firstMatch
        XCTAssertTrue(statusLabel.waitForExistence(timeout: 5))
        let copiedText = (statusLabel.value as? String) ?? statusLabel.label
        XCTAssertTrue(copiedText.contains("Copied") && copiedText.contains("TSV"), "Expected Cmd+C to copy TSV, got: \(copiedText)")

        app.typeKey("v", modifierFlags: .command)
        let pasteInput = tableWindow.descendants(matching: .any).matching(identifier: "tsvPasteInputField").firstMatch
        XCTAssertTrue(pasteInput.waitForExistence(timeout: 5), "Expected Cmd+V to open TSV Paste Preview sheet")
        let cancelPaste = tableWindow.sheets.buttons["Cancel"].firstMatch
        if cancelPaste.waitForExistence(timeout: 3) {
            cancelPaste.click()
        } else {
            app.typeKey(.escape, modifierFlags: [])
        }
        XCTAssertTrue(waitForDisappearance(pasteInput, timeout: 5))

        app.typeKey("f", modifierFlags: .command)
        let findField = tableWindow.descendants(matching: .any).matching(identifier: "tableFindTextField").firstMatch
        XCTAssertTrue(findField.waitForExistence(timeout: 5), "Expected Cmd+F to open Find & Replace sheet")
        let cancelFind = tableWindow.sheets.buttons["Cancel"].firstMatch
        if cancelFind.waitForExistence(timeout: 3) {
            cancelFind.click()
        } else {
            app.typeKey(.escape, modifierFlags: [])
        }
        XCTAssertTrue(waitForDisappearance(findField, timeout: 5))

        let firstCell = tableWindow.buttons["metadataTableCell_characteristics[organism]_1"].firstMatch
        XCTAssertTrue(firstCell.waitForExistence(timeout: 5))
        firstCell.press()

        let editor = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@ OR title == %@", "metadata-value-editor", "Edit Value")).firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let valueField = firstExisting(editor.textFields["metadataValueField"], editor.textViews["metadataValueField"])
        XCTAssertTrue(valueField.waitForExistence(timeout: 10))
        valueField.press()
        valueField.typeText("Homo sapiens")
        saveMetadataValue(in: editor, app: app)

        XCTAssertTrue(tableWindow.waitForExistence(timeout: 5))

        let undoButton = tableWindow.buttons["metadataUndoButton"].firstMatch
        XCTAssertTrue(undoButton.waitForExistence(timeout: 5))
        XCTAssertTrue(undoButton.isEnabled, "Expected Undo to be enabled after editing cell")

        app.typeKey("z", modifierFlags: .command)
        let undoStatusPredicate = NSPredicate(format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", "Undo", "Undo")
        let undoExp = expectation(for: undoStatusPredicate, evaluatedWith: statusLabel)
        wait(for: [undoExp], timeout: 5)

        app.typeKey("z", modifierFlags: [.command, .shift])
        let redoStatusPredicate = NSPredicate(format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", "Redo", "Redo")
        let redoExp = expectation(for: redoStatusPredicate, evaluatedWith: statusLabel)
        wait(for: [redoExp], timeout: 5)
    }
    #endif

    @MainActor
    private func saveMetadataValue(in editor: XCUIElement, app: XCUIApplication) {
        let direct = editor.buttons["saveMetadataValueButton"].firstMatch
        if direct.waitForExistence(timeout: 3) && direct.isHittable {
            direct.press()
            return
        }
        #if os(macOS)
        let overflow = firstExisting(editor.popUpButtons["more toolbar items"], editor.buttons["more toolbar items"])
        XCTAssertTrue(overflow.waitForExistence(timeout: 5))
        overflow.click()
        let item = overflow.menuItems.matching(NSPredicate(format: "title == %@ OR label == %@", "Save", "Save")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
        #else
        XCTFail("Save button not found")
        #endif
    }

    @MainActor
    func testExploreInstrumentsTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("explore-instruments", in: app)

        XCTAssertTrue(waitForStepTitle("Open Instruments", in: app))
        tapTab("tab_Inventory", fallbackLabel: "Inventory", in: app)
        tapSegment("Instruments", in: app)

        XCTAssertTrue(waitForStepTitle("Inspect Probe Sonicator (Cell Disruptor)", in: app))
        let sonicatorRow = app.staticTexts["instrument.row.900000101"].firstMatch
        scrollInstrumentListUntilHittable(sonicatorRow, in: app)
        XCTAssertTrue(sonicatorRow.waitForExistence(timeout: 10))
        sonicatorRow.press()

        XCTAssertTrue(waitForStepTitle("Inspect Beckman Avanti Centrifuge", in: app))
        let centrifugeRow = app.staticTexts["instrument.row.900000102"].firstMatch
        if !centrifugeRow.waitForExistence(timeout: 2) {
            #if os(iOS)
            navigateBack(in: app)
            #endif
        }
        scrollInstrumentListUntilHittable(centrifugeRow, in: app)
        XCTAssertTrue(centrifugeRow.waitForExistence(timeout: 10))
        centrifugeRow.press()

        XCTAssertTrue(waitForStepTitle("Bookings, maintenance, and labels", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "explore-instruments", in: app)
    }

    @MainActor
    func testRichMediaNotesTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("rich-media-notes", in: app)

        XCTAssertTrue(waitForStepTitle("Open Rab10 Prep, Batch 12", in: app))
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        let seededSessionRow = elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(seededSessionRow.waitForExistence(timeout: 10))
        seededSessionRow.press()

        XCTAssertTrue(waitForStepTitle("Review the photo and audio transcript", in: app))
        let nextButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        nextButton.press()

        XCTAssertTrue(waitForStepTitle("Draw and save a Sketch", in: app))
        let step1AddButton = app.buttons.matching(identifier: "addStepAnnotationButton").element(boundBy: 0)
        scrollUntilHittable(step1AddButton, in: app)
        XCTAssertTrue(step1AddButton.waitForExistence(timeout: 10))
        step1AddButton.press()

        let sketchKind = app.buttons["annotationKind_sketch"].firstMatch
        XCTAssertTrue(sketchKind.waitForExistence(timeout: 5))
        sketchKind.press()

        let sketchCanvas = firstExisting(app.otherElements["sketchCanvas"].firstMatch, app.images["sketchCanvas"].firstMatch)
        XCTAssertTrue(sketchCanvas.waitForExistence(timeout: 5))
        let start = sketchCanvas.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4))
        let end = sketchCanvas.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.6))
        #if os(macOS)
        start.click(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        #else
        start.press(forDuration: 0.1, thenDragTo: end)
        #endif

        let saveSketchButton = app.buttons["saveSketchButton"].firstMatch
        XCTAssertTrue(saveSketchButton.waitForExistence(timeout: 5))
        saveSketchButton.press()

        XCTAssertTrue(waitForStepTitle("Log an observation on step 2", in: app))
        let step2AddButton = addAnnotationButton(belowTimerOf: Self.timedStepID, in: app)
        XCTAssertTrue(step2AddButton.waitForExistence(timeout: 10))
        step2AddButton.press()

        let textKind = app.buttons["annotationKind_text"].firstMatch
        XCTAssertTrue(textKind.waitForExistence(timeout: 5))
        textKind.press()

        let textEditor = firstExisting(app.textViews["noteTextField"].firstMatch, app.textFields["noteTextField"].firstMatch)
        XCTAssertTrue(textEditor.waitForExistence(timeout: 5))
        textEditor.press()
        textEditor.typeText("Shaker speed verified at 200 rpm")
        app.buttons["saveNoteButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Audio, video, and offline transcription", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "rich-media-notes", in: app)
    }

    @MainActor
    func testActiveTimersTutorialEndToEnd() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        startTutorial("active-timers", in: app)

        XCTAssertTrue(waitForStepTitle("Open Rab10 Prep, Batch 12", in: app))
        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)

        let seededSessionRow = elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(seededSessionRow.waitForExistence(timeout: 10))
        seededSessionRow.press()

        XCTAssertTrue(waitForStepTitle("Resume the paused incubation timer", in: app))
        let overnightStart = app.buttons["startStepTimerButton_\(Self.timedStepID)"].firstMatch
        scrollUntilHittable(overnightStart, in: app)
        XCTAssertTrue(overnightStart.waitForExistence(timeout: 10))
        overnightStart.press()

        XCTAssertTrue(waitForStepTitle("Start a second timer concurrently", in: app))
        let phosStart = app.buttons["startStepTimerButton_\(Self.phosphorylationStep1ID)"].firstMatch
        scrollUntilHittable(phosStart, in: app)
        XCTAssertTrue(phosStart.waitForExistence(timeout: 10))
        phosStart.press()

        XCTAssertTrue(waitForStepTitle("Reset the Overnight culture timer", in: app))
        let overnightReset = app.buttons["resetStepTimerButton_\(Self.timedStepID)"].firstMatch
        scrollUpUntilHittable(overnightReset, in: app)
        XCTAssertTrue(overnightReset.waitForExistence(timeout: 10))
        overnightReset.press()

        let confirmOvernightReset = app.buttons["confirmResetTimerButton_\(Self.timedStepID)"].firstMatch
        XCTAssertTrue(confirmOvernightReset.waitForExistence(timeout: 5))
        confirmOvernightReset.press()

        XCTAssertTrue(waitForStepTitle("Alerts and live timer sync", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.press()

        assertUserNotebookIntact(in: app)
        openTutorialsFromSettings(in: app)
        assertTutorialStatus("Completed", for: "active-timers", in: app)
    }

    @MainActor
    func testTutorialListSearchesAndFiltersByStatus() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)
        let root = settingsWindowRoot(in: app)
        attachScreenshot(named: "tutorial-list-grouped", window: root, in: app)

        let searchField = root.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.press()
        searchField.typeText("molarity")

        XCTAssertTrue(root.buttons["tutorialStartButton_lab-annotations"].firstMatch.waitForExistence(timeout: 5))
        let runASession = root.buttons["tutorialStartButton_run-a-session"].firstMatch
        XCTAssertTrue(runASession.waitForNonExistence(timeout: 5))

        attachScreenshot(named: "tutorial-list-search", window: root, in: app)

        chooseTutorialStatusFilter("Completed", in: app)
        XCTAssertTrue(root.descendants(matching: .any)["tutorialNoMatches"].firstMatch.waitForExistence(timeout: 5))

        chooseTutorialStatusFilter("Not started", in: app)
        XCTAssertTrue(root.buttons["tutorialStartButton_lab-annotations"].firstMatch.waitForExistence(timeout: 5))

        chooseTutorialStatusFilter("All", in: app)
        #if os(iOS)
        let clearButton = searchField.buttons["Clear text"].firstMatch
        XCTAssertTrue(clearButton.waitForExistence(timeout: 5))
        clearButton.press()
        #else
        searchField.press()
        searchField.typeKey("a", modifierFlags: .command)
        searchField.typeKey(.delete, modifierFlags: [])
        #endif
        XCTAssertTrue(runASession.waitForExistence(timeout: 5))
    }

    @MainActor
    private func chooseTutorialStatusFilter(_ label: String, in app: XCUIApplication) {
        let root = settingsWindowRoot(in: app)
        #if os(macOS)
        let picker = root.popUpButtons["tutorialStatusFilter"].firstMatch
        #else
        let picker = root.buttons["tutorialStatusFilter"].firstMatch
        #endif
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.press()
        #if os(macOS)
        let option = app.menuItems[label].firstMatch
        #else
        let option = app.buttons[label].firstMatch
        #endif
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.press()
    }

    @MainActor
    func testKeepExploringKeepsTutorialBannerVisible() throws {
        let app = launchInUserOfflineNotebook()
        openTutorialsFromSettings(in: app)

        startTutorial("project-and-job", in: app)

        completeProjectAndJobSteps(captureAnchors: false, in: app)

        XCTAssertTrue(waitForCompletionDialog(in: app))
        app.buttons["tutorialFinishKeepExploringButton"].firstMatch.press()

        let dialogGone = waitForDisappearance(app.staticTexts["tutorialCompleteTitle"].firstMatch, timeout: 5)
        XCTAssertTrue(dialogGone)
        XCTAssertTrue(
            app.otherElements["tutorialNotebookBanner"].exists
                || elementContaining("Tutorial notebook:", in: app).waitForExistence(timeout: 5)
        )

        app.buttons["tutorialBannerExitButton"].firstMatch.press()
        let confirmLeave = app.buttons["confirmExitTutorialButton"].firstMatch
        XCTAssertTrue(confirmLeave.waitForExistence(timeout: 5))
        confirmLeave.press()

        assertUserNotebookIntact(in: app)
    }

    @MainActor
    private func completeProjectAndJobSteps(captureAnchors: Bool, in app: XCUIApplication) {
        XCTAssertTrue(waitForStepTitle("Open Projects", in: app))
        tapTab("tab_Jobs", fallbackLabel: "Jobs", in: app)
        if captureAnchors {
            attachScreenshot(named: "toolbar-anchor-jobs-projects", in: app)
        }

        tapToolbarButton("projectsLink", label: "Projects", in: app)
        XCTAssertTrue(waitForStepTitle("Open Rab10 Structural Studies", in: app))

        let projectRow = firstExisting(
            app.staticTexts["project.row.\(Self.seededProjectID)"].firstMatch,
            app.buttons["project.row.\(Self.seededProjectID)"].firstMatch
        )
        XCTAssertTrue(projectRow.waitForExistence(timeout: 10))
        projectRow.press()

        XCTAssertTrue(waitForStepTitle("Open Jobs", in: app))
        if !app.buttons["Done"].firstMatch.waitForExistence(timeout: 2) {
            navigateBack(in: app)
        }
        let doneButton = app.buttons["Done"].firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.press()

        XCTAssertTrue(waitForStepTitle("Create a draft instrument job", in: app))
        if captureAnchors {
            attachScreenshot(named: "toolbar-anchor-jobs-newJob", in: app)
        }

        openNewJobSheet(in: app)
        let jobNameField = app.textFields["newJobNameField"].firstMatch
        XCTAssertTrue(jobNameField.waitForExistence(timeout: 5))
        jobNameField.press()
        jobNameField.typeText("Rab10 MS Run")

        selectProjectInNewJobSheet(Self.seededProjectName, in: app)
        app.buttons["createJobButton"].firstMatch.press()

        XCTAssertTrue(waitForStepTitle("Next steps with a server", in: app))
        let finishButton = app.buttons["tutorialNextButton"].firstMatch
        XCTAssertTrue(finishButton.waitForExistence(timeout: 5))
        finishButton.press()
    }

    @MainActor
    private func launchInUserOfflineNotebook() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launchEnvironment["CUPCAKE_UI_TEST_SAMPLE_PHOTO_B64"] = Self.samplePhotoBase64
        app.launch()

        let continueOfflineButton = app.buttons["continueOfflineButton"].firstMatch
        XCTAssertTrue(continueOfflineButton.waitForExistence(timeout: 10))
        continueOfflineButton.press()

        tapToolbarButton("newProtocolButton", label: "New Protocol", in: app)
        let titleField = app.textFields["newProtocolTitleField"].firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.press()
        titleField.typeText(Self.userProtocolTitle)
        app.buttons["createProtocolButton"].firstMatch.press()

        XCTAssertTrue(elementContaining(Self.userProtocolTitle, in: app).waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func openTutorialsFromSettings(in app: XCUIApplication) {
        let settingsRoot = openHelpFromSettings(in: app)

        let tutorialButton = firstExisting(
            settingsRoot.buttons["settingsTutorialButton"].firstMatch,
            settingsRoot.buttons["Tutorial"].firstMatch
        )
        XCTAssertTrue(tutorialButton.waitForExistence(timeout: 10))
        tutorialButton.press()

        XCTAssertTrue(settingsRoot.buttons["tutorialStartButton_run-a-session"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    private func openHelpFromSettings(in app: XCUIApplication) -> XCUIElement {
        openSettingsSection("help", label: "Help", in: app)
    }

    @MainActor
    private func openSettingsSection(_ section: String, label: String, in app: XCUIApplication) -> XCUIElement {
        ensureTabBarVisible(in: app)
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 5))
        let settingsRoot: XCUIElement = settingsWindow
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app)
        let settingsRoot: XCUIElement = app
        #endif

        let sectionItem = firstExisting(
            settingsRoot.staticTexts["settingsSidebarItem_\(section)"].firstMatch,
            settingsRoot.buttons["settingsSidebarItem_\(section)"].firstMatch,
            elementContaining(label, in: settingsRoot)
        )
        XCTAssertTrue(sectionItem.waitForExistence(timeout: 10))
        sectionItem.press()
        return settingsRoot
    }

    @MainActor
    private func closeSettings(in app: XCUIApplication) {
        #if os(macOS)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings")).firstMatch
        if settingsWindow.exists {
            settingsWindow.click()
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(waitForDisappearance(settingsWindow, timeout: 5))
        }
        #else
        let doneButton = app.buttons["doneButton"].firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.press()
        #endif
    }

    @MainActor
    private func assertUserNotebookIntact(in app: XCUIApplication) {
        XCTAssertTrue(waitForDisappearance(app.buttons["tutorialBannerExitButton"].firstMatch, timeout: 10))
        ensureTabBarVisible(in: app)

        tapTab("tab_Protocols", fallbackLabel: "Protocols", in: app)
        XCTAssertTrue(elementContaining(Self.userProtocolTitle, in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(elementContaining(Self.rab10ProtocolTitle, in: app).waitForExistence(timeout: 2))

        tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)
        XCTAssertTrue(elementContaining("No Sessions", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(elementContaining(Self.seededSessionName, in: app).waitForExistence(timeout: 1))

        tapTab("tab_Jobs", fallbackLabel: "Jobs", in: app)
        XCTAssertTrue(elementContaining("No Jobs", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(elementContaining("QC Metadata Review", in: app).waitForExistence(timeout: 1))

        tapTab("tab_Protocols", fallbackLabel: "Protocols", in: app)
    }

    @MainActor
    private func startTutorial(_ tutorialID: String, in app: XCUIApplication) {
        let root = settingsWindowRoot(in: app)
        let startButton = root.buttons["tutorialStartButton_\(tutorialID)"].firstMatch
        scrollSettingsUntilHittable(startButton, in: root, app: app)
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
        startButton.press()
    }

    @MainActor
    private func settingsWindowRoot(in app: XCUIApplication) -> XCUIElement {
        CupcakeUITestHelpers.settingsWindowRoot(in: app)
    }

    @MainActor
    private func scrollSettingsUntilHittable(_ element: XCUIElement, in root: XCUIElement, app: XCUIApplication) {
        CupcakeUITestHelpers.scrollSettingsUntilHittable(element, in: root, app: app)
    }

    @MainActor
    private func runBenchCommandAndConfirm(_ command: String, in app: XCUIApplication) {
        let commandField = app.textFields["benchCommandTextField"].firstMatch
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        commandField.press()
        commandField.typeText(command)
        app.buttons["benchRunCommandButton"].firstMatch.press()

        let confirmButton = app.buttons["benchConfirmButton"].firstMatch
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5))
        if !confirmButton.isHittable {
            scrollUntilHittable(confirmButton, in: app)
        }
        confirmButton.press()
    }

    @MainActor
    private func assertTutorialStatus(_ expected: String, for tutorialID: String, in app: XCUIApplication) {
        let root = settingsWindowRoot(in: app)
        let statusElement = root.staticTexts["tutorialStatus_\(tutorialID)"].firstMatch
        scrollSettingsUntilHittable(statusElement, in: root, app: app)
        XCTAssertTrue(statusElement.waitForExistence(timeout: 5))
        let actual = (statusElement.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? statusElement.label
        XCTAssertEqual(actual, expected)
    }

    @MainActor
    private func openNewJobSheet(in app: XCUIApplication) {
        #if os(macOS)
        app.typeKey("n", modifierFlags: [.command, .shift])
        if app.textFields["newJobNameField"].waitForExistence(timeout: 3) {
            return
        }
        #endif
        tapToolbarButton("newJobButton", label: "New Job", in: app)
    }

    @MainActor
    private func selectProjectInNewJobSheet(_ projectName: String, in app: XCUIApplication) {
        let picker = firstExisting(
            app.popUpButtons["newJobExistingProjectPicker"].firstMatch,
            app.buttons["newJobExistingProjectPicker"].firstMatch
        )
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.press()

        let option = firstExisting(
            app.menuItems[projectName].firstMatch,
            app.buttons[projectName].firstMatch,
            app.staticTexts[projectName].firstMatch
        )
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.press()
    }

    @MainActor
    private func waitForStepTitle(_ expected: String, in app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "label == %@ OR value == %@", expected, expected)
        let matching = app.staticTexts.matching(predicate).firstMatch
        return matching.waitForExistence(timeout: timeout)
    }

    @MainActor
    private func waitForCompletionDialog(in app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
        app.buttons["tutorialFinishBackToNotebookButton"].firstMatch.waitForExistence(timeout: timeout)
    }

    @MainActor
    private func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        CupcakeUITestHelpers.waitForDisappearance(element, timeout: timeout)
    }

    @MainActor
    private func attachScreenshot(named name: String, window: XCUIElement? = nil, in app: XCUIApplication) {
        #if os(macOS)
        let mainWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "main")).firstMatch
        let target = window ?? (mainWindow.exists ? mainWindow : app.windows.firstMatch)
        let screenshot = target.exists ? target.screenshot() : XCUIScreen.main.screenshot()
        #else
        let screenshot = app.windows.firstMatch.exists ? app.windows.firstMatch.screenshot() : XCUIScreen.main.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func ensureTabBarVisible(in app: XCUIApplication) {
        CupcakeUITestHelpers.ensureTabBarVisible(in: app)
    }

    @MainActor
    private func scrollInstrumentListUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 {
            if element.exists && element.isHittable {
                let frame = element.frame
                let card = app.otherElements["tutorialCalloutCard"].firstMatch
                if !card.exists || !card.frame.intersects(frame) {
                    return
                }
            }
            #if os(macOS)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).scroll(byDeltaX: 0, deltaY: -180)
            #else
            let list = app.collectionViews.firstMatch
            if list.exists {
                list.swipeUp(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
            #endif
        }
    }

    @MainActor
    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 {
            if element.exists && element.isHittable {
                let frame = element.frame
                let card = app.otherElements["tutorialCalloutCard"].firstMatch
                if !card.exists || !card.frame.intersects(frame) {
                    return
                }
            }
            #if os(macOS)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).scroll(byDeltaX: 0, deltaY: -180)
            #else
            app.swipeUp(velocity: .slow)
            #endif
        }
    }

    @MainActor
    private func addAnnotationButton(belowTimerOf stepID: String, in app: XCUIApplication) -> XCUIElement {
        let startTimer = app.buttons["startStepTimerButton_\(stepID)"].firstMatch
        scrollUntilHittable(startTimer, in: app)
        XCTAssertTrue(startTimer.waitForExistence(timeout: 10))
        let addButtons = app.buttons.matching(identifier: "addStepAnnotationButton")
        for _ in 0..<6 {
            let timerBottom = startTimer.frame.maxY
            let below = addButtons.allElementsBoundByIndex.filter { $0.frame.minY > timerBottom }
            if let candidate = below.min(by: { $0.frame.minY < $1.frame.minY }) {
                let card = app.otherElements["tutorialCalloutCard"].firstMatch
                if candidate.isHittable && (!card.exists || !card.frame.intersects(candidate.frame)) {
                    return candidate
                }
            }
            #if os(macOS)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).scroll(byDeltaX: 0, deltaY: -120)
            #else
            app.swipeUp(velocity: .slow)
            #endif
        }
        return addButtons.firstMatch
    }

    @MainActor
    private func scrollUpUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 {
            if element.exists && element.isHittable {
                let frame = element.frame
                let card = app.otherElements["tutorialCalloutCard"].firstMatch
                let coveredByCard = card.exists && card.frame.intersects(frame)
                #if os(macOS)
                let aboveVisibleContent = false
                #else
                let navigationBar = app.navigationBars.firstMatch
                let aboveVisibleContent = navigationBar.exists && frame.minY < navigationBar.frame.maxY
                #endif
                if !coveredByCard && !aboveVisibleContent {
                    return
                }
            }
            #if os(macOS)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).scroll(byDeltaX: 0, deltaY: 180)
            #else
            app.swipeDown(velocity: .slow)
            #endif
        }
    }

    private func firstExisting(_ candidates: XCUIElement..., timeout: TimeInterval = 5) -> XCUIElement {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for candidate in candidates where candidate.waitForExistence(timeout: 0.4) {
                return candidate
            }
        } while Date() < deadline
        return candidates[0]
    }

    private func elementContainingExcludingTutorialCard(_ substring: String, in root: XCUIElement) -> XCUIElement {
        CupcakeUITestHelpers.elementContainingExcludingTutorialCard(substring, in: root)
    }

    private func elementContaining(_ substring: String, in root: XCUIElement) -> XCUIElement {
        CupcakeUITestHelpers.elementContaining(substring, in: root)
    }

    @MainActor
    private func tapTab(_ identifier: String, fallbackLabel: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        CupcakeUITestHelpers.tapTab(identifier, fallbackLabel: fallbackLabel, in: app, timeout: timeout)
    }

    @MainActor
    private func replaceText(in field: XCUIElement, with text: String, app: XCUIApplication) {
        field.press()
        #if os(macOS)
        field.typeKey("a", modifierFlags: .command)
        field.typeText(text)
        #else
        let existing = (field.value as? String) ?? ""
        let placeholder = field.placeholderValue ?? ""
        if !existing.isEmpty && existing != placeholder {
            field.press(forDuration: 1.0)
            let selectAll = firstExisting(app.menuItems["Select All"].firstMatch, app.buttons["Select All"].firstMatch)
            XCTAssertTrue(selectAll.waitForExistence(timeout: 5))
            selectAll.press()
        }
        field.typeText(text)
        #endif
    }

    @MainActor
    private func tapSegment(_ label: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        let segment = firstExisting(app.radioButtons[label].firstMatch, app.buttons[label].firstMatch)
        XCTAssertTrue(segment.waitForExistence(timeout: timeout))
        segment.press()
    }

    @MainActor
    private func navigateBack(in app: XCUIApplication) {
        CupcakeUITestHelpers.navigateBack(in: app)
    }

    @MainActor
    private func tapToolbarButton(_ identifier: String, label: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        CupcakeUITestHelpers.tapToolbarButton(identifier, label: label, in: app, timeout: timeout)
    }
}
