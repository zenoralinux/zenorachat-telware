# Zenora chat Android branding and splash

## Canonical app mark

- Source asset: `assets/icon/zenora_chat_icon.png`.
- Android launcher icons are regenerated from this asset by `dart run flutter_launcher_icons`.
- The same source image is copied to `android/app/src/main/res/drawable/zenora_splash_icon.png` for the native launch window.

## Splash behavior

- Android 12 and newer use the system splash API with the Zenora icon.
- Android 6–11 use the matching `launch_background` drawable.
- Flutter keeps a minimal centered Zenora icon while the existing authentication initialization completes.
- Native and Flutter splash backgrounds use `#151E27`, matching the current app scaffold background.
- Authentication routing and its initialization timing are intentionally unchanged.

## Compatibility decisions

The Android `applicationId`, Kotlin namespace/package, and existing `telware://` deep-link filter are intentionally preserved. Changing the application ID would make the release appear as a different Android app, and removing the existing link filter could break installed OAuth/deep-link entry points. These identifiers can be migrated separately after the production link contract is confirmed.
