.PHONY: build test app install clean

APP_BUNDLE := dist/iPhoneKeyBridge.app

build:
	swift build

test:
	swift run KeyBridgeSelfTest

app:
	./scripts/build_app.sh

install: app
	rm -rf /Applications/KeyBridge.app
	cp -R "$(APP_BUNDLE)" /Applications/KeyBridge.app
	@echo "✅ Installed to /Applications/KeyBridge.app"

clean:
	swift package clean
	rm -rf dist
