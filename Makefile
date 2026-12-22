DESTINATION ?= platform=iOS Simulator,name=iPhone 17 Pro
SOURCES = Package.swift Sources Tests

.PHONY: check format lint test

check: lint test

format:
	swift format --in-place --recursive $(SOURCES)

lint:
	swift format lint --strict --recursive $(SOURCES)
	swiftlint --strict --quiet

# The package is iOS-only, so `swift test` on macOS does not work.
test:
	xcodebuild test -scheme swift-voice-composer -destination '$(DESTINATION)' -quiet
