# Manual test plan (physical devices)

Automated tests cover the rules, the save file and a scripted play-through.
They cannot judge feel, frame rate, sound or real fingers. Run this list on
real hardware before publishing. Mark each line PASS / FAIL and note the
device.

Suggested devices: one small Android phone (about 5.5", mid-range), one recent
iPhone with a notch or Dynamic Island, and one tablet if you intend to support
tablets.

## Install and first launch

- [ ] Fresh install starts with no network connection and reaches the home screen.
- [ ] Nothing important sits under the notch, status bar or home indicator.
- [ ] PLAY starts the tutorial; the onboarding card disappears after about 3 seconds or on tap.
- [ ] The tutorial can be completed without being told what to do (watch a new player, do not coach).

## Core feel

- [ ] Touch-and-hold hooks the lit crane with no noticeable delay.
- [ ] Letting go while the rope glows lands on the pad; the half-second slow motion plays.
- [ ] Swipe down dives. A normal hold is never mistaken for a swipe.
- [ ] Missing a roof and re-hooking while falling works.
- [ ] Play 10 runs: every death has an obvious cause shown on the result screen.
- [ ] Frame rate looks smooth for a 5-minute run (no growing stutter).

## Interruptions

- [ ] Phone call / notification shade during a run: the game is paused when you return.
- [ ] Press the home button mid-run, reopen: the pause menu is showing; Resume continues.
- [ ] Force-close mid-run, reopen: home offers CONTINUE RUN from the last rooftop.
- [ ] Android back button: pauses during play, closes dialogs, leaves the app from home.
- [ ] Rotate the device: the game stays in portrait.

## Settings

- [ ] Music and sound sliders change volume independently; both at zero is silent.
- [ ] Vibration off stops all vibration.
- [ ] Reduce motion removes slow motion, screen shake and most particles; the game is still fully playable.
- [ ] Larger text applies on the next screen and nothing is clipped.
- [ ] Reset progress asks first, then clears scores and unlocks but keeps settings.
- [ ] Privacy and Credits & licences open and scroll.

## Progress

- [ ] Deliver parcels, end the run: stamps shown on the result screen match the wallet on home.
- [ ] Buy an item in the wardrobe: stamps drop by exactly its cost; it is equipped and visible in play.
- [ ] Close and reopen the app: best score, stamps, unlocks and settings are all still there.

## Sound (not yet reviewed by ear)

- [ ] Music loops without a gap or click.
- [ ] No effect is harsh, too loud relative to the others, or annoying after 5 minutes.
- [ ] Sound stops when the app goes to the background.

## Soak

- [ ] Play for 20 minutes including many quick retries: no crash, no slowdown, no stuck screen.
