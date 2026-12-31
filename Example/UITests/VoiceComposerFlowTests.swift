import XCTest

@MainActor
final class VoiceComposerFlowTests: XCTestCase {
  #if TINYASR_DEMO
    func testTinyASRSelection() {
      // given
      let app = launch()
      app.buttons["demo.options"].tap()
      app.buttons["Standalone dictation"].tap()

      // when
      let recognition = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recognition'"))
      recognition.firstMatch.tap()
      app.buttons["TinyASR"].tap()

      // then
      let language = app.buttons.matching(
        NSPredicate(format: "label BEGINSWITH 'Speech language'")
      ).firstMatch
      XCTAssertTrue(
        language.label.contains("Auto-detect") || language.value as? String == "Auto-detect"
      )
      language.tap()
      app.buttons["Russian"].tap()
      XCTAssertTrue(language.label.contains("Russian") || language.value as? String == "Russian")
    }
  #endif

  func testStandaloneDictationKeepsItsDraftSeparateFromThePanel() {
    // given
    let app = launch()
    let options = app.buttons["demo.options"]
    let open = app.buttons["Standalone dictation"]
    let draft = app.descendants(matching: .any)["dictation.draft"]

    // when
    options.tap()
    open.tap()
    XCTAssertTrue(draft.waitForExistence(timeout: 5))
    draft.tap()
    draft.typeText("Meet at seven")
    app.buttons["Done"].firstMatch.tap()

    // then
    XCTAssertTrue(app.buttons["Start recording"].waitForExistence(timeout: 5))
    options.tap()
    open.tap()
    XCTAssertTrue(draft.waitForExistence(timeout: 5))
    XCTAssertEqual(draft.value as? String, "Meet at seven")
    snapshot("Standalone dictation")
  }

  func testAlternateHostRestoresSelectionOnlyAfterDiscard() {
    // given
    let app = launch("-alternate")
    let field = app.textFields["alternate.field"]
    app.buttons["alternate.start"].tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))

    // when
    app.buttons["voiceComposer.capture"].tap()
    XCTAssertTrue(app.buttons["voiceComposer.submitText"].waitForExistence(timeout: 5))
    XCTAssertFalse(field.exists)
    app.buttons["voiceComposer.remove"].tap()

    // then
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Coffee at seven")
    field.typeText("eight")
    XCTAssertEqual(field.value as? String, "Coffee at eight")
  }

  func testAudioOnlyNeverOffersText() {
    // given
    let app = launch("-audio-only")
    let field = app.descendants(matching: .any)["voiceComposer.input"]
    XCTAssertFalse(field.exists)
    app.buttons["voiceComposer.capture"].tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))

    // when
    app.buttons["voiceComposer.capture"].tap()
    let submit = app.buttons["voiceComposer.submitAudio"]
    XCTAssertTrue(submit.waitForExistence(timeout: 5))

    // then
    XCTAssertFalse(app.buttons["voiceComposer.submitText"].exists)
    XCTAssertFalse(field.exists)
    XCTAssertFalse(app.buttons["voiceComposer.enhance"].exists)
    XCTAssertEqual(submit.label, "Send voice message")
    snapshot("Audio only")
    submit.tap()
    XCTAssertTrue(app.buttons["demo.acceptedAudio"].waitForExistence(timeout: 5))
  }

  func testALongModelDownloadSaysHowFarItIs() {
    // given
    let app = launch("-manual-model", "-record")
    let status = app.staticTexts["voiceComposer.status"]
    let send = app.buttons["voiceComposer.submitText"]
    XCTAssertTrue(status.waitForExistence(timeout: 5))
    XCTAssertEqual(status.label, "Downloading speech model…")

    // when
    app.buttons["voiceComposer.capture"].tap()
    waitUntilEnabled(app.buttons["voiceComposer.play"])
    XCTAssertEqual(status.label, "Downloading speech model… 40%")
    XCTAssertTrue(send.exists)
    XCTAssertFalse(send.isEnabled)
    snapshot("Downloading model")

    // then
    app.buttons["demo.input"].tap()
    app.buttons["Finish download"].tap()
    waitUntilEnabled(send, timeout: 20)
    XCTAssertFalse(status.exists)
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

  func testVoiceIsSentFromThePlayer() {
    // given
    let app = launch()
    let capture = app.buttons["voiceComposer.capture"]
    let sendText = app.buttons["voiceComposer.submitText"]
    let sendAudio = app.buttons["voiceComposer.submitAudio"]
    capture.tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))
    XCTAssertFalse(sendText.exists)
    XCTAssertFalse(sendAudio.exists)
    snapshot("Recording")

    // when
    capture.tap()
    XCTAssertTrue(sendAudio.waitForExistence(timeout: 5))
    XCTAssertEqual(sendText.label, "Send text")
    XCTAssertEqual(sendAudio.label, "Send voice message")
    snapshot("Paused")
    app.buttons["voiceComposer.play"].tap()
    XCTAssertTrue(app.buttons["Add to recording"].waitForExistence(timeout: 5))
    waitUntilEnabled(capture)
    capture.tap()
    XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 5))
    XCTAssertFalse(sendAudio.exists)
    capture.tap()

    // then
    XCTAssertTrue(sendAudio.waitForExistence(timeout: 5))
    waitUntilEnabled(sendAudio)
    sendAudio.tap()
    XCTAssertTrue(app.buttons["Start recording"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["demo.acceptedAudio"].exists)
    snapshot("Delivered")
  }

  func testEnhancementAndReturn() {
    // given
    let app = launch("-native")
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
    snapshot("Transcript")

    // when
    improve.tap()
    let restore = app.buttons["voiceComposer.restore"]
    XCTAssertTrue(restore.waitForExistence(timeout: 5))
    waitUntilEnabled(confirmText)
    XCTAssertFalse(app.buttons["voiceComposer.submitAudio"].exists)
    snapshot("Enhanced")
    restore.tap()

    // then
    XCTAssertTrue(confirmText.waitForExistence(timeout: 5))
    XCTAssertFalse(restore.exists)
    XCTAssertTrue(app.buttons["voiceComposer.submitAudio"].exists)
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
    XCTAssertFalse(app.buttons["voiceComposer.submitAudio"].exists)
    XCTAssertEqual(app.buttons["voiceComposer.submitText"].label, "Send text")
  }

  func testMultilineRetryInNotes() {
    // given
    let app = launch("-notes", "-fail-first")
    let field = app.textViews["voiceComposer.input"]
    field.tap()
    field.typeText("Seven\nEight")
    let submit = app.buttons["voiceComposer.submitText"]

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

  private func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval = 6) {
    let enabled = NSPredicate(format: "exists == true AND enabled == true")
    let ready = XCTNSPredicateExpectation(predicate: enabled, object: element)
    wait(for: [ready], timeout: timeout)
  }

  private func snapshot(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
