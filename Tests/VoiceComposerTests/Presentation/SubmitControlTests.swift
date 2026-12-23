import Testing

@testable import VoiceComposer

struct SubmitControlTests {
  @Test(arguments: [
    (
      SubmissionMode.textAndAudio(primary: .text), MessageFormat.text, [MessageFormat.text, .audio]
    ),
    (.textAndAudio(primary: .audio), .audio, [.text, .audio]),
    (.textOnly, .text, [.text]),
    (.audioOnly, .audio, [.audio]),
  ])
  func eachModeOffersItsFormatsWithOnePrimary(
    mode: SubmissionMode,
    primary: MessageFormat,
    offered: [MessageFormat]
  ) throws {
    // given
    var state = ComposerState(mode: mode)

    // when
    _ = try state.review()
    let controls = [MessageFormat.text, .audio].compactMap(state.submitControl)

    // then
    #expect(controls.map(\.format) == offered)
    #expect(controls.filter(\.isPrimary).map(\.format) == [primary])
  }

  @Test func theRecordingIsReadyBeforeItsWords() throws {
    // given
    var state = ComposerState()
    let id = try state.record()

    // when
    state.stop(attempt: id)
    state.readyAudio(attempt: id)

    // then
    #expect(state.submitControl(for: .audio)?.isEnabled == true)
    #expect(state.submitControl(for: .text)?.isEnabled == false)
  }

  @Test func theEditorConfirmsOnlyItsText() throws {
    // given
    var state = ComposerState(mode: .textAndAudio(primary: .audio))
    _ = try state.review()

    // when
    state.send(.action(.editor(.openEditor(offset: 0))))

    // then
    #expect(state.submitControl(for: .audio) == nil)
    #expect(state.submitControl(for: .text)?.isPrimary == true)
  }

  @Test func theOtherFormatLeadsWhenTheAppStopsTakingThePreferredOne() throws {
    // given
    var state = ComposerState(mode: .textAndAudio(primary: .text))
    _ = try state.review()

    // when
    state.configuration.submissionMode = .audioOnly

    // then
    #expect(state.primaryFormat == .audio)
    #expect(state.status == nil)
  }
}
