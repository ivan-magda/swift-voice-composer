# Agent instructions

VoiceComposer is an open-source Swift package for iOS and iPadOS 16+ and macOS 13+: a ready-made input panel where the user speaks first, then chooses text or voice.

## Read before changing

- Any feature, API or behavior → the relevant sections of `docs/VoiceComposer-PRD.md` (Russian).
- Motion and transitions → PRD section 3 and `docs/reference/README.md`.
- Panel look or behavior → check the counterpart in `UIKit/` and `AppKit/` (`ComposerLayout.swift` and `MacComposerLayout.swift`). Change both unless the difference is specific to one platform.
- Apple APIs → read the docs as Markdown through [Sosumi](https://sosumi.ai/#http): replace `developer.apple.com` with `sosumi.ai` in the URL, as in [SpeechAnalyzer](https://sosumi.ai/documentation/speech/speechanalyzer). Check availability against the installed SDK; fall back to Apple's site if a page is missing.

## Commands

- `make format`, inspect the diff, then `make check` (strict lint, simulator tests) before calling a Swift change done.
- Use `make test` for simulator tests and `make test DESTINATION='platform=macOS'` for native Mac tests. Keep both paths on Xcode. Override the simulator with `DESTINATION`. Use `make test-ui` for the scripted demo UI tests.

## Code style

- Swift 6 language mode. Nonisolated async functions run on the caller's actor (`NonisolatedNonsendingByDefault`); mark work that must leave it `@concurrent`.
- Apple swift-format owns layout (2 spaces, 100 columns); SwiftLint owns correctness and idiom. Fix the code rather than disabling a rule.
- Group private helpers in extensions under `// MARK: - <Group Name>`, with `private` on each member, not on the extension.
- Code, comments and public docs are in English; `docs/` research is in Russian.
- Tests use Swift Testing with `// given`, `// when`, `// then`. Test transitions with a scripted recognizer and controlled time, not real speech or sleeps.

## Code readability

Readability is a requirement for every change, including tests, previews and command-line tools. Review the formatted diff as a reader before considering the work complete.

- Give each enum case its own `case` declaration on a separate line. Separate related groups with a blank line. Name errors so the cause is clear at the throw site, as in `throw RecordingError.microphoneAccessDenied`.
- Give each logical step room. Use blank lines between validation, preparation, side effects and result handling. In tests, keep setup, the action and assertions visually distinct.
- Expand control flow, error handling and nontrivial closures over multiple lines. Keep each statement on its own line. Short, clear expressions can stay on one line.
- Wrap long declarations and calls after the opening parenthesis, put one parameter or argument per line and align the closing parenthesis with the start of the call. Split long conditions by meaning.
- Extract a named value or small function when it makes a complex condition or a stage of work easier to follow. Use names that explain intent. Reserve comments for constraints and decisions the code cannot express.
- Keep the repository's swift-format and SwiftLint rules. Check that the code still reads naturally after `make format`. A clean lint result alone does not establish readability.

## Skills

- `uikit-expert` for the panel, `swiftui-expert-skill` for the wrapper, `swift-concurrency` for isolation and cancellation, `mobile-design-ios` for appearance (its iOS 26 advice needs an iOS 16 fallback).
- `pragmatic-testing` before touching tests, then `swift-testing-expert`; `swiftui-pro` for SwiftUI review.
- Use `cross-check` with another model for plans, architecture decisions, PRD changes and research.
- Run `cross-review` before committing a change and before completing a task spanning several commits. Review the integration across those commits. Verify each finding against the code and PRD. Fix only confirmed issues.

## Release continuity

- Read `HANDOFF.md`, `PLAN.md` and `docs/Verification.md` before resuming. Keep the plan current. The latest v1 decisions in PRD sections 1 and 3 take precedence over historical sketches.
- Review motion against the original MOV and `docs/reviews/telegram-motion.md`. Record simulator and device builds, inspect real timestamps, normal and slowed playback, and request an independent multimodal visual assessment. Test motion, low power, app visibility, Reduce Motion and both themes separately.
- Use `cross-review` for intermediate significant commits. Before declaring v1 complete, run up to five full independent passes. Each pass receives the **entire repository**, including unchanged code, tests, docs and media. Verify all claims, fix confirmed failures and repeat until a complete pass finds no new errors or the cap is reached. Record coverage and unresolved issues. Do not count partial reviews as full passes.
- Use a separate session per document and window. Keep team IDs, provisioning profiles, device identifiers, personal test recordings and logs out of commits. The original reference contains private correspondence. Never publish this history as the public release. Prepare a separate clean export without rewriting development history.
