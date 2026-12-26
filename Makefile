.PHONY: build test app dmg install clean

APP_BUNDLE := dist/KeyBridge.app

build:
	swift build

test:
	swift run KeyBridgeSelfTest
	python3 scripts/test_web_client.py

app:
	./scripts/build_app.sh

dmg:
	./scripts/build_dmg.sh

install: app
	rm -rf /Applications/KeyBridge.app
	cp -R "$(APP_BUNDLE)" /Applications/KeyBridge.app
	@echo "✅ Installed to /Applications/KeyBridge.app"

clean:
	swift package clean
	rm -rf dist
