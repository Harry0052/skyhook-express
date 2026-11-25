# Known issues and open risks

Priorities: **P0** blocks release, **P1** should be resolved before a public
launch, **P2** is polish. Nothing here is hidden behind a passing test.

## P0

None known.

## P1

| # | Issue | Why it matters | What to do |
|---|---|---|---|
| 1 | Never run on a physical phone or tablet. | Touch feel, frame rate, notch handling, vibration and battery use are unverified. Everything was tested with scripted touches on a software renderer. | Run `docs/MANUAL_TEST.md` on real devices. |
| 2 | Audio has not been listened to by a person. | All sounds and the music loop are synthesised by code and checked only numerically (levels, length, loop seam). They may sound harsh, dull or repetitive. | Listen on a phone speaker and headphones; tune `tools/make_audio.py` or replace files in `assets/audio`. |
| 3 | Bundle identifier is a placeholder (`com.harry0052.skyhookexpress`). | It cannot be changed after the first store upload. | Decide the final id before uploading. |
| 4 | Only a debug-signed APK was built. | Store builds need a release keystore (Android App Bundle) and a Mac with Xcode (iOS). | Follow `docs/EXPORT.md`. |

## P2

| # | Issue | Notes |
|---|---|---|
| 5 | "Larger text" applies from the next screen, not instantly. | A toast says so. |
| 6 | Shape edges are not anti-aliased (the Compatibility renderer has no 2D MSAA). | Invisible on high-density phone screens; slightly visible on low-density tablets. |
| 7 | One music loop for the whole game. | A second loop for menus would add variety. |
| 8 | English only. | All text is in code; no localisation tables yet. |
| 9 | A resumed run restarts at the start of its last rooftop. | By design (checkpoints are taken on landing); up to one roof of distance is replayed. |
| 10 | The debug APK manifest lists `android.permission.DUMP` (from Godot's debug template). | Confirm it is absent from the release build's manifest before upload. |
| 11 | Safe-area insets were only exercised with simulated values. | Real cut-out shapes should be checked on a notched device. |
| 12 | Difficulty curve is a first hypothesis. | Speed ramps over 56 rooftops, then the city repeats on a 64-rooftop cycle. Tune with real players. |
