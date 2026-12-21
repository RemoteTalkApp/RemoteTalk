SWIFT = xcrun swiftc -target arm64-apple-macos14.0 -warnings-as-errors
SIGN_IDENTITY ?= -
CORE = $(wildcard Sources/*.swift)
APP = $(wildcard App/*.swift)
BUNDLE = .build/RemoteTalk.app
BIN = $(BUNDLE)/Contents/MacOS/RemoteTalk

.PHONY: all test
all: $(BIN)
	@revision=unknown; \
	if test -e .git && git rev-parse --verify HEAD >/dev/null; then \
		revision=$$(git rev-parse --short=10 HEAD) || exit 1; \
		changes=$$(git status --porcelain --untracked-files=normal) || exit 1; \
		if test -n "$$changes"; then revision="$$revision-modified"; fi; \
	fi; \
	plutil -replace RemoteTalkRevision -string "$$revision" "$(BUNDLE)/Contents/Info.plist"
	codesign --force --sign "$(SIGN_IDENTITY)" $(if $(filter-out -,$(SIGN_IDENTITY)),--options runtime) $(BUNDLE)
	codesign --verify --strict $(BUNDLE)

$(BIN): $(CORE) $(APP) $(wildcard App/*.lproj/InfoPlist.strings) App/PhonePeer.js App/Info.plist App/RemoteTalk.icns LICENSE MiVibe-LICENSE Makefile
	mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources
	cp App/Info.plist $(BUNDLE)/Contents/Info.plist
	cp LICENSE MiVibe-LICENSE $(BUNDLE)/Contents/Resources/
	cp App/PhonePeer.js App/RemoteTalk.icns $(BUNDLE)/Contents/Resources/
	cp -R App/*.lproj $(BUNDLE)/Contents/Resources/
	$(SWIFT) -whole-module-optimization -O $(CORE) $(APP) -o $@

test: .build/tests
	.build/tests

.build/tests: $(CORE) Tests/main.swift Makefile
	mkdir -p .build
	$(SWIFT) $(CORE) Tests/main.swift -o $@
