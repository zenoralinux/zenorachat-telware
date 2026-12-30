# Zenora chat — Flutter client

This repository contains the Flutter client for **Zenora chat**, the messaging application connected to the Zenora Web/API service.

## Project overview

The mobile client is built with Flutter and Dart. It provides messaging, groups and channels, media sharing, voice/video notes, contacts, privacy controls, and account settings.

## Requirements

- Flutter SDK: `3.29.3`
- Dart SDK bundled with Flutter
- Android Studio / Android SDK for Android builds
- Access to the Zenora API environment

## Getting started

```bash
git clone https://github.com/zenoralinux/zenorachat-telware.git
cd zenorachat-telware
flutter pub get
```

Create `lib/.env` from `lib/.env_example` and configure the Zenora API values before running the application.

```bash
flutter run
```

## Android release

The supported production package is the Android `arm64-v8a` APK. The GitHub Actions workflow `.github/workflows/zenora-release-apk.yml` generates the launcher icon from `assets/icon/zenora_chat_icon.png`, builds the release APK, and publishes the APK and SHA-256 checksum to GitHub Releases.

The APK is signed in CI with the repository's private Zenora release key. Configure the `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` Actions secrets; the private keystore itself must never be committed to the repository. The workflow verifies the signing certificate fingerprint before calculating the published APK checksum. The certificate check reads the `apksigner` V3 signer output and compares its SHA-256 digest with the pinned Zenora certificate.

## Branding

- App display name: **Zenora chat**
- Canonical app icon: `assets/icon/zenora_chat_icon.png`
- Android splash background: `#151E27`
- Native and Flutter splash screens use the same Zenora mark.

See [Android branding and splash](docs/zenora-android-branding-splash.md) for the implementation details.

## Development

Run the test suite with:

```bash
flutter test
```

Run static analysis with:

```bash
flutter analyze
```

Project architecture, contribution, testing, and coding guidance are available under `docs/`.
