# Skyhook Express

**[Play it in your browser](https://harry0052.github.io/skyhook-express/)**: on a computer it runs inside a phone frame (use the mouse as a finger); on a phone it opens full screen. No install, nothing to sign up for.


An original endless-arcade mobile game built with **Godot 4.7** and GDScript.

Swing through a dusk skyline as a parcel courier. Hold to hook a crane, let go
to launch, land on the glowing pads to build a chain, and carry parcels through
delivery rings to earn stamps for the wardrobe.

Portrait, one thumb, fully offline. No accounts, ads, analytics or purchases.

| Home | Tutorial | Play | Results | Wardrobe |
|---|---|---|---|---|
| ![Home](store/screenshots/01_home.png) | ![Tutorial](store/screenshots/02_tutorial.png) | ![Play](store/screenshots/03_swing.png) | ![Results](store/screenshots/05_results.png) | ![Wardrobe](store/screenshots/06_wardrobe.png) |

## Status

Release candidate for a first small launch. What that means precisely:

- **Verified here:** automated tests of the rules, save data and level
  generation; an automated play-through that drives every screen with real
  touch events at four screen sizes; a 20-minute random-input soak; a fairness
  sweep of every gap in every pooled city; and a debug Android build. Numbers
  and raw evidence are in [docs/TEST_REPORT.md](docs/TEST_REPORT.md).
- **Not verified here:** play on a physical phone or tablet, frame rate on real
  hardware, and how the sound actually sounds (it is synthesised by code and has
  not been listened to by a person). See [docs/MANUAL_TEST.md](docs/MANUAL_TEST.md)
  for the device checklist to run before publishing.
- **Needs you:** developer accounts, signing keys, a final bundle identifier and
  the store submission itself. See [docs/EXPORT.md](docs/EXPORT.md).

Known issues are listed, with priorities, in [docs/BUGS.md](docs/BUGS.md).

## How to play

| Input | Action |
|---|---|
| Touch and hold | Hook the crane that is lit up |
| Let go | Launch (the rope glows when a release will land on the next pad) |
| Swipe down | Dive straight down |

- Landing on a glowing pad is a **perfect** landing and extends the chain.
  The chain multiplies score and deepens the rope colour at 3, 5 and 10.
- Pick up parcels, then fly through a ring to deliver them. Each delivery is one
  **stamp**, banked when the run ends.
- Hitting the street, a billboard or a patrol drone ends the run. A missed roof
  can still be saved if a crane is in reach.
- Stamps unlock cosmetic outfits, grapple lines and a second neighbourhood.

## Run it

1. Install [Godot 4.7.x](https://godotengine.org/download) (standard build).
2. Open `project.godot` in the editor and press Play, or from a terminal:

```bash
godot --path .
```

On a desktop the mouse acts as a finger.

## Tests

```bash
godot --headless --path . --import
```

```bash
godot --headless --path . --script res://tests/run_tests.gd
```

The second command exits non-zero if any test fails. Run a subset with
`-- --only=<text>`, for example `-- --only=test_grapple`.

The automated play-through needs a display (use `xvfb-run` on a headless box):

```bash
tools/run_bot.sh bot_smoke.gd /tmp/skyhook-shots 390x844
```

It writes screenshots and a `report.json` to the output folder and exits
non-zero on any failure or engine error. `tools/collect_evidence.sh` runs
everything and refreshes `docs/evidence/`; `tools/make_test_report.py` then
rebuilds `docs/TEST_REPORT.md` from it.

## Project layout

```text
main.tscn               boot scene
scenes/                 home, game, results, wardrobe (thin wrappers around scripts/ui)
scripts/core/           boot, palette, content loading, progression rules
scripts/game/           simulation, level generator, auto-player (no rendering code)
scripts/ui/             screens, HUD and all drawing code
kit/                    shared foundation: save file, audio, screen flow, widgets, test tools
data/                   tuning.json, chunks.json (authored skyline), catalog.json, reach.json
assets/                 fonts (OFL), synthesised audio, icons
tests/                  headless tests and play-test bot scenarios
tools/                  content and asset tools (audio, icons, calibration, reports)
docs/                   test report, device test plan, export steps, store listing, bugs
```

Game rules never touch nodes: `scripts/game/sky_sim.gd` is a fixed-step
simulation that the screens only read from. That is what makes the rules
testable without a display and identical at 30, 60 or 120 fps.

## Tuning and content

- All balance numbers live in `data/tuning.json`.
- The skyline is authored in `data/chunks.json` as 8-rooftop chunks. Gap widths
  are derived from the measured swing reach in `data/reach.json`, so the ideal
  release always lands on the next roof's pad.
- If you change swing physics, regenerate the reach table and re-verify:

```bash
godot --headless --path . --script res://tools/calibrate_reach.gd
```

```bash
godot --headless --path . --script res://tools/verify_seed_pool.gd
```

- Sound is rendered by `tools/make_audio.py` (needs `numpy`, `scipy`,
  `soundfile`). Icons are rasterised from `icon.svg` by `tools/make_icons.gd`.

## Browser preview

The playable page linked at the top is the game's real web export (Godot,
single-threaded, so it runs on plain static hosting) inside a phone-frame page.
It lives on the `gh-pages` branch and is served by GitHub Pages. To rebuild it:

```bash
tools/make_web_preview.sh /tmp/preview
```

Then commit the contents of that folder to `gh-pages`. Progress in the browser
is saved in the browser's own storage.

## Credits and licences

Game design, code, art and audio in this repository are original to this
project. See [LICENSE.md](LICENSE.md) for terms and third-party notices
(Godot Engine, and the Fredoka and Lilita One fonts under the SIL Open Font
License). The design brief this was built from is kept as
[GAME_BLUEPRINT.md](GAME_BLUEPRINT.md).
