DESTINATION ?= platform=iOS Simulator,name=iPhone 17 Pro
SOURCES = Package.swift Sources Tests Example $(wildcard docs/experiments)
EXPORT ?= .build/export

.PHONY: check export format lint test test-mac test-ui

check: lint test

format:
	swift format --in-place --recursive $(SOURCES)

lint:
	swift format lint --strict --recursive $(SOURCES)
	swiftlint --strict --quiet

test:
	xcodebuild test -scheme swift-voice-composer -destination '$(DESTINATION)' -quiet

test-mac:
	$(MAKE) test DESTINATION='platform=macOS'

test-ui:
	xcodebuild test -project Example/VoiceComposerDemo.xcodeproj -scheme VoiceComposerDemo \
		-destination '$(DESTINATION)' -parallel-testing-enabled NO -quiet

# The public tree without history, research and private recordings. See .gitattributes.
export:
	rm -rf '$(EXPORT)'
	mkdir -p '$(EXPORT)'
	git archive HEAD | tar -x -C '$(EXPORT)'
