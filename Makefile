.PHONY: help setup android-env oauth spm icons watch prod dmg prod-windows ios-sim ios ipa apk aab android test analyze

DEFINES = --dart-define-from-file=build/oauth-defines.json

# iOS/macOS plugins are linked with Swift Package Manager (no CocoaPods needed).
# The switch lives in a project-local Flutter config so other projects are untouched.
# That config (.flutter-config/settings) belongs to each machine and is not in
# git: `make` creates it, and the Android targets add a suitable JDK on first use.
export XDG_CONFIG_HOME := $(CURDIR)/.flutter-config
FLUTTER_SETTINGS := .flutter-config/settings

help:
	@echo "make watch          chạy ứng dụng macOS (debug, hot reload)"
	@echo "make prod           dựng bản macOS release (build/macos/Build/Products/Release/Neo Authenticator.app)"
	@echo "make dmg            đóng gói bản release thành dist/NeoAuthenticator-<phiên bản>.dmg"
	@echo "make icons          vẽ lại logo và xuất icon macOS + Windows"
	@echo "make prod-windows   dựng bản Windows release (chạy trên Windows)"
	@echo "make ios-sim        chạy bản iPhone trên iOS Simulator đang mở (debug)"
	@echo "make ios            dựng bản iOS release (cần Team ký mã trong Xcode)"
	@echo "make ipa            dựng và ký tệp .ipa cho App Store (cần tài khoản Apple Developer Program)"
	@echo "make android        chạy bản Android trên máy/emulator đang kết nối (debug)"
	@echo "make apk            dựng APK Android release (build/app/outputs/flutter-apk/)"
	@echo "make aab            dựng gói .aab cho Google Play (cần android/key.properties)"
	@echo "make test           chạy kiểm thử"

setup:
	@test -f $(FLUTTER_SETTINGS) || { mkdir -p .flutter-config && printf '{\n  "enable-swift-package-manager": true\n}\n' > $(FLUTTER_SETTINGS); }

# Gradle 8.12 runs on Java 17–21, while a recent Android Studio bundles a newer
# JDK. Pick one once (NEO_JDK=… to choose; if the machine has none, Temurin 21 is
# downloaded into ~/.cache/neo-authenticator) and remember it in the local config.
# The Android SDK is found the usual way (Android Studio's default folder, or
# ANDROID_HOME); `flutter config --android-sdk …` sets another one.
android-env: setup
	@jdk=$$(sed -n 's/.*"jdk-dir": *"\([^"]*\)".*/\1/p' $(FLUTTER_SETTINGS)); \
	if [ -n "$$NEO_JDK" ] || ! sh tool/find_jdk.sh "$$jdk"; then \
	  jdk=$$(sh tool/find_jdk.sh --install) || { echo "Không có JDK 17–21 cho Gradle và không tải được. Cài một bản (ví dụ: brew install openjdk@21) hoặc chạy lại với NEO_JDK=<thư mục JDK>."; exit 1; }; \
	  flutter config --jdk-dir "$$jdk" >/dev/null && echo "JDK cho Android: $$jdk"; \
	fi
	@if [ -n "$$ANDROID_HOME" ] && ! grep -q '"android-sdk"' $(FLUTTER_SETTINGS); then flutter config --android-sdk "$$ANDROID_HOME" >/dev/null; fi

oauth: spm
	@dart run tool/oauth_defines.dart

# A plain `flutter` call (IDE, terminal) without the local config falls back to
# CocoaPods and regenerates the Podfile + Pods includes; drop them again.
spm: setup
	@rm -f macos/Podfile macos/Podfile.lock ios/Podfile ios/Podfile.lock
	@sed -i '' '/Pods-Runner/d' macos/Flutter/Flutter-Debug.xcconfig macos/Flutter/Flutter-Release.xcconfig ios/Flutter/Debug.xcconfig ios/Flutter/Release.xcconfig

icons:
	flutter test tool/app_icon_test.dart

watch: oauth
	flutter run -d macos $(DEFINES)

prod: oauth
	flutter build macos --release $(DEFINES)

VERSION := $(shell sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
APP := build/macos/Build/Products/Release/Neo Authenticator.app
DMG := dist/NeoAuthenticator-$(VERSION).dmg

dmg: prod
	@rm -rf build/dmg && mkdir -p build/dmg dist
	@cp -R "$(APP)" build/dmg/
	@ln -s /Applications build/dmg/Applications
	@rm -f "$(DMG)"
	hdiutil create -volname "Neo Authenticator" -srcfolder build/dmg -fs HFS+ -format UDZO -imagekey zlib-level=9 "$(DMG)"
	@hdiutil verify "$(DMG)"
	@echo "→ $(DMG)"

prod-windows: oauth
	flutter build windows --release $(DEFINES)

# iOS plugins also go through Swift Package Manager; the simulator build is
# arm64-only (see ios/Flutter/*.xcconfig).
BOOTED_SIM = $(shell xcrun simctl list devices booted | grep -Eo '[0-9A-F-]{36}' | head -1)

ios-sim: oauth
	flutter run -d $(BOOTED_SIM) $(DEFINES)

ios: oauth
	flutter build ios --release $(DEFINES)

# Signs with the team set in Xcode (Runner → Signing & Capabilities) and writes
# build/ios/ipa/*.ipa, ready for Transporter or `xcrun altool --upload-app`.
ipa: oauth
	flutter build ipa --release --export-options-plist=ios/ExportOptions.plist $(DEFINES)
	@echo "→ build/ios/ipa/"

android: android-env oauth
	flutter run -d android $(DEFINES)

apk: android-env oauth
	flutter build apk --release $(DEFINES)

aab: android-env oauth
	@test -f android/key.properties || (echo "Thiếu android/key.properties (upload key)"; exit 1)
	flutter build appbundle --release $(DEFINES)
	@echo "→ build/app/outputs/bundle/release/app-release.aab"

test: setup
	flutter test

analyze: setup
	flutter analyze
