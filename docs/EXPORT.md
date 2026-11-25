# Building and publishing

Export presets for Android, iOS and Web are in `export_presets.cfg`. Nothing in
this repository contains signing keys or passwords, and none should ever be
committed (`.gitignore` blocks `*.keystore` and `*.jks`).

## Before the first store upload

1. **Choose the final bundle identifier.** The presets use
   `com.harry0052.skyhookexpress` as a placeholder. This id is permanent once
   an app is published, so change it now if you want a different one
   (Project → Export → Android → Package → Unique Name, and iOS → Bundle
   Identifier).
2. Run the device checklist in [MANUAL_TEST.md](MANUAL_TEST.md) on at least one
   small Android phone and one iPhone.
3. Prepare the store listing from [STORE_LISTING.md](STORE_LISTING.md). The
   privacy policy is [../PRIVACY.md](../PRIVACY.md); stores need it at a public
   URL (the file's GitHub URL works).

## Android

### Debug build (to try on your phone)

1. Install Godot 4.7.x and its export templates (Editor → Manage Export
   Templates).
2. Install the Android SDK and a JDK 17+, then point Godot at them in
   Editor → Editor Settings → Export → Android.
3. Build:

```bash
godot --headless --path . --export-debug "Android" build/skyhook-express-debug.apk
```

4. Install it on a phone with USB debugging on:

```bash
adb install -r build/skyhook-express-debug.apk
```

### Release build for Google Play

Google Play requires an Android App Bundle (`.aab`) signed with your own
upload key.

1. Create an upload keystore once and keep it somewhere safe and backed up:

```bash
keytool -genkeypair -v -keystore upload.keystore -alias upload -keyalg RSA -keysize 2048 -validity 10000
```

2. In Project → Export → Android: enable **Use Gradle Build**, set **Export
   Format** to AAB, and install the Android build template when prompted.
3. Enter the release keystore path, alias and passwords in the export dialog
   (these are stored in `.godot/export_credentials.cfg`, which is not
   committed).
4. Raise `version/code` by one for every upload.
5. Export with **Export Project**, or:

```bash
godot --headless --path . --export-release "Android" build/skyhook-express.aab
```

6. Upload the `.aab` in the Play Console, complete the Data safety form (the
   answer is "no data collected or shared") and the content rating
   questionnaire.

Target API level: use the newest Godot 4.7.x export templates so the build
targets the API level Google Play currently requires.

## iOS

An App Store build must be made on a Mac with Xcode and an Apple Developer
Program membership. It cannot be produced on Windows or Linux.

1. On the Mac, install Godot 4.7.x, its export templates and Xcode.
2. In Project → Export → iOS set your **App Store Team ID** and confirm the
   bundle identifier.
3. Export the Xcode project:

```bash
godot --headless --path . --export-release "iOS" build/ios/skyhook-express.xcodeproj
```

4. Open the project in Xcode, select your team for signing, then
   Product → Archive and upload with the Organizer.
5. In App Store Connect, set the privacy "nutrition label" to **Data Not
   Collected** and add the listing text and screenshots.

## Web (optional demo build)

```bash
godot --headless --path . --export-release "Web" build/web/index.html
```

Serve the `build/web` folder from any static web host. This is handy for
letting people try the game from a link; it is not a store build.

## What has actually been built so far

See [TEST_REPORT.md](TEST_REPORT.md) for which of these exports were really run
and what was checked on the output.
