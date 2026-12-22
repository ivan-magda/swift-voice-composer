import XCTest

@MainActor
final class VoiceComposerFlowTests: XCTestCase {
  func testAlternateHostRestoresSelectionOnlyAfterDiscard() {
    // given
    let app = launch("-alternate")
    let field = app.textFields["alternate.field"]
    app.buttons["alternate.start"].tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))

    // when
    app.buttons["voiceComposer.capture"].tap()
    XCTAssertTrue(app.segmentedControls["voiceComposer.format"].waitForExistence(timeout: 5))
    XCTAssertFalse(field.exists)
    app.buttons["voiceComposer.remove"].tap()

    // then
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Coffee at seven")
    field.typeText("eight")
    XCTAssertEqual(field.value as? String, "Coffee at eight")
  }

  func testAudioOnlyNeverOffersAFieldOrSelector() {
    // given
    let app = launch("-audio-only")
    let field = app.descendants(matching: .any)["voiceComposer.input"]
    XCTAssertFalse(field.exists)
    app.buttons["voiceComposer.capture"].tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))

    // when
    app.buttons["voiceComposer.capture"].tap()
    let submit = app.buttons["voiceComposer.submit"]
    XCTAssertTrue(submit.waitForExistence(timeout: 5))

    // then
    XCTAssertFalse(app.segmentedControls["voiceComposer.format"].exists)
    XCTAssertFalse(field.exists)
    XCTAssertFalse(app.buttons["voiceComposer.enhance"].exists)
    XCTAssertEqual(submit.label, "Send voice message")
    snapshot("Audio only")
    submit.tap()
    XCTAssertTrue(app.buttons["demo.acceptedAudio"].waitForExistence(timeout: 5))
  }

  func testSwitchingDocumentsPausesAndRestoresTheRecording() {
    // given
    let app = launch("-record")
    let documents = app.segmentedControls["demo.document"]
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))

    // when
    documents.buttons["Notes"].tap()
    XCTAssertTrue(app.buttons["Start recording"].waitForExistence(timeout: 5))
    documents.buttons["Chat"].tap()

    // then
    XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Add to recording"].exists)
    XCTAssertFalse(app.buttons["Pause recording"].exists)
  }

  func testFormatPicker() {
    // given
    let app = launch()
    let capture = app.buttons["voiceComposer.capture"]
    let submit = app.buttons["voiceComposer.submit"]
    let picker = app.segmentedControls["voiceComposer.format"]
    capture.tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))
    XCTAssertFalse(submit.exists)
    XCTAssertFalse(picker.exists)
    snapshot("Recording")

    // when
    capture.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(picker.buttons["Text"].isSelected)
    picker.buttons["Audio"].tap()
    XCTAssertEqual(submit.label, "Send voice message")
    snapshot("Audio")
    app.buttons["voiceComposer.play"].tap()
    XCTAssertTrue(app.buttons["Add to recording"].waitForExistence(timeout: 5))
    waitUntilEnabled(capture)
    capture.tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))
    XCTAssertFalse(submit.exists)
    capture.tap()

    // then
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(picker.buttons["Audio"].isSelected)
    waitUntilEnabled(submit)
    submit.tap()
    XCTAssertTrue(app.buttons["Start recording"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["demo.acceptedAudio"].exists)
    snapshot("Delivered")
  }

  func testEnhancementAndReturn() {
    // given
    let app = launch("-native", "-direct")
    let capture = app.buttons["voiceComposer.capture"]
    capture.tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))
    let words = app.descendants(matching: .any)["voiceComposer.input"]
    let phrase = NSPredicate(format: "value CONTAINS 'by the'")
    wait(for: [XCTNSPredicateExpectation(predicate: phrase, object: words)], timeout: 6)
    capture.tap()
    let improve = app.buttons["voiceComposer.enhance"]
    XCTAssertTrue(improve.waitForExistence(timeout: 5))
    let confirmText = app.buttons["voiceComposer.submitText"]
    XCTAssertTrue(confirmText.isEnabled)
    XCTAssertEqual(confirmText.label, "Send text")
    snapshot("Direct actions")

    // when
    improve.tap()
    let restore = app.buttons["voiceComposer.restore"]
    XCTAssertTrue(restore.waitForExistence(timeout: 5))
    let submit = app.buttons["voiceComposer.submit"]
    waitUntilEnabled(submit)
    XCTAssertEqual(submit.label, "Send text")
    snapshot("Enhanced")
    restore.tap()

    // then
    XCTAssertTrue(confirmText.waitForExistence(timeout: 5))
    XCTAssertFalse(restore.exists)
    XCTAssertEqual(submit.label, "Send voice message")
    confirmText.tap()
    let original = "Let’s meet, let’s meet at seven by the station."
    XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5))
  }

  func testFirstEditRetiresAudio() {
    // given
    let app = launch("-record", "-audio-first")
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))
    app.buttons["voiceComposer.capture"].tap()
    let field = app.textViews["voiceComposer.input"]
    XCTAssertTrue(app.buttons["voiceComposer.enhance"].waitForExistence(timeout: 5))

    // when
    app.descendants(matching: .any)["voiceComposer.input"].tap()
    let restore = app.buttons["voiceComposer.restore"]
    XCTAssertTrue(restore.waitForExistence(timeout: 5))
    snapshot("Editor")
    field.typeText("Hello ")

    // then
    XCTAssertFalse(restore.exists)
    XCTAssertFalse(app.segmentedControls["voiceComposer.format"].exists)
    XCTAssertEqual(app.buttons["voiceComposer.submit"].label, "Send text")
  }

  func testMultilineRetryInNotes() {
    // given
    let app = launch("-notes", "-fail-first")
    let field = app.textViews["voiceComposer.input"]
    field.tap()
    field.typeText("Seven\nEight")
    let submit = app.buttons["voiceComposer.submit"]

    // when
    submit.tap()
    let status = app.staticTexts["voiceComposer.status"]
    XCTAssertTrue(status.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Seven\nEight")
    snapshot("Retry")
    submit.tap()

    // then
    XCTAssertTrue(app.staticTexts["Seven\nEight"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Start recording"].exists)
  }
}

// MARK: - UI automation

extension VoiceComposerFlowTests {
  private func launch(_ options: String...) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + options
    app.launch()
    return app
  }

  private func waitUntilEnabled(_ element: XCUIElement) {
    let enabled = NSPredicate(format: "exists == true AND enabled == true")
    let ready = XCTNSPredicateExpectation(predicate: enabled, object: element)
    wait(for: [ready], timeout: 6)
  }

  private func snapshot(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
