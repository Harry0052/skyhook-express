# 01. Skyhook Express — production-ready AI build brief

**Type:** Endless arcade  
**Target:** Android and iOS mobile  
**Orientation / presentation:** Portrait, stylized 2.5D / lightweight 3D  
**Default engine:** Godot 4.x + GDScript (self-contained project; no backend for MVP)  
**Document purpose:** Paste the milestone prompts below into an AI coding agent **one at a time**. This is a specification and build plan, not a claim that a completed game already exists.

## 1. Product vision

**Pitch:** Swing through an endless skyline as a package courier; every clean landing extends a momentum chain.

**Player fantasy / emotional promise:** Within the first 10–20 seconds, a player should understand what the game asks them to do, perform the core action, receive instant unmistakable feedback, and want one more attempt or discovery. The game should make progress visually obvious—without deceptive reward loops or forcing purchases.

**Audience:** Casual mobile players who value short sessions, strong tactile control, and collectible long-term progress.

**One-line success criterion:** A first-time player can complete the core interaction without developer explanation, can tell why they won or lost, and can reliably resume saved progress after restarting the app.

## 2. Non-negotiable gameplay design

| Dimension | Specification |
|---|---|
| Controls | Touch-and-hold grapples to a valid anchor ahead; release launches; swipe down fast-drops to the next roof. |
| Moment-to-moment loop | Spot highlighted anchor → attach → build swing momentum → release through parcel or landing ring → earn score/combo → repeat at rising speed. |
| Success / score | No level completion in endless mode; a run succeeds when it banks score and at least one delivery. Score = distance + delivery bonuses + uninterrupted perfect-landings combo. |
| Failure / recovery | Collision with street or obstacle ends run; missing one roof may be recoverable if a grapple is in range. |
| Signature delight | A 0.5-second slow-motion camera and satisfying zip sound on a perfect release; chain colors deepen at 3/5/10 perfect moves. |
| Long-term progression | Bank delivery stamps to unlock neighborhoods, courier outfits, grappler skins; upgrades cosmetic in leaderboard mode. |

**Design discipline:** Start with one playable level/route/room that proves the above loop. No splash-screen animation, store, social feature, or content expansion before it feels good under touch input.

## 3. MVP boundaries

**First genuinely playable slice:** One procedural 8-rooftop loop with 3 anchor types, 1 parcel, street death, landing score, retry and persistent best score.

**Small release-worthy content set:** Three authored skyline chunks; two hazard types (billboard, drone); 3 delivery ring positions; 2 outfits; first 30-second tutorial.

**Deliberate exclusions:** Multiplayer races, 15 city themes, live courier economy, online leaderboard until 60fps and reliable collisions.

**Core tuning starting values (hypotheses, not proven balance):** Tutorial should require at most 3 interactions; touch targets should aim for at least 48×48 logical px with generous hit areas; a single interaction should respond promptly (target under ~100 ms perceived input-to-feedback); allow fast retry within ~2 seconds for retry-based games; save after meaningful milestones and on normal app pause; do not require sign-in or internet for base play. Tune these through actual device tests.

## 4. Art direction and mobile UI/UX

**Visual identity:** Toy-like high-contrast towers, dusk gradients, chunky silhouettes, readable glowing anchors and flat shadows.

**Color tokens:** #14213D navy; #4DD5FF cyan; #FFB45E amber; #F7F8FC snow  
**Typography:** Use a friendly highly legible sans-serif (e.g. a properly licensed bundled font) with clear weight hierarchy; no tiny instructions over moving backgrounds.  
**Motion:** Strong anticipation and impact on success; no animation that blocks controls; reduced-motion toggle for all major camera shakes, flashes and confetti.  
**Sound:** 4-layer palette (tap / success / failure / ambience), with independent music and SFX settings. Use original/licensed sounds.  
**Scale:** Design for ~390×844 logical portrait baseline, or ~844×390 landscape baseline as appropriate; verify safe area, device cutouts and varying aspect ratios.  
**Accessibility:** Not just color: include symbols/shape/labels for important states, adjustable sound, haptics toggle if applicable, text scale tolerance, and forgiving touch sampling.

**Screen flow (each functional, never decorative):** Home; 3-second onboarding; HUD (distance/combo/parcels); pause/settings; run summary; wardrobe.

**UI composition:**
- **Home:** Logo/title, one prominent PLAY/CONTINUE button, a concise progress badge, and a secondary settings entry; no noisy stack of competing CTAs.
- **Gameplay:** Put moment-to-moment information near the top, thumbs/primary actions near the bottom where they cannot obscure the target, and present goals in a single glance.
- **Feedback:** Valid interaction = micro-animation + sound cue; invalid interaction = specific explanation; success = visible progress change and an immediate next action.
- **Pause:** Resume, Restart (with confirmation if it loses a meaningful run), sound/motion options, exit to home. Pause must freeze timers and physics appropriately.
- **Result:** Clearly state outcome and why; show earned currency/collectibles only if actually granted; offer retry/next stage and home.

**Visual asset rule:** Prototype with clean primitives and hand-authored SVG/PNG shapes or simple Godot meshes first. Replace them later with coherent original/licensed art. Do not scrape other games' sprites or use copyrighted characters. Every interactive object needs obvious affordance and matching collision bounds.

## 5. Gameplay state, architecture and saved data

**Suggested project layout:**

```text
res://
  main.tscn
  scenes/          # home, gameplay, results, progress, settings
  scripts/core/    # game state, scene flow, event bus (small), pause
  scripts/game/    # rules/physics/AI separated from presentation
  scripts/ui/      # HUD, touch affordances, accessible feedback
  data/            # versioned levels, creatures, recipes or waves
  assets/          # original/appropriately licensed art and audio
  tests/           # headless logic tests and smoke runner
```

**Subsystems to implement:** GrappleController (rope length/tension); AnchorRegistry; RoofChunkSpawner seeded; CourierState; ScoreCombo; DeliveryPickup; SessionManager.

**State machine:** `BOOT → HOME → TUTORIAL (if needed) → PLAYING → PAUSED → RESULTS → HOME/NEXT`. For low-pressure builder/creative games, replace RESULTS with a nonblocking success/reveal panel. All transitions must be idempotent; prevent duplicate success, double rewards, duplicate input and multiple scene loads.

**Data contract:** Create `save_version = 1`; record settings, tutorial_complete, unlocked_content_ids, completed_level_ids, best_score_or_medals, and the game-specific state needed for Skyhook Express. Persist to `user://save.json` using a temporary file + replacement strategy where supported; validate loaded data, repair invalid fields, keep defaults, and reserve a migration function for future versions. Offline play must work from first launch. Never treat cosmetic screenshots or local memory as persisted progress.

**Content contract:** Use data resources or structured JSON for authored levels, recipes, maps and tuning. Avoid hardcoding 30 levels into a single controller. Store a short deterministic test fixture or reference solution for each puzzle-like level. Keep balance numbers in one tuning resource, not scattered magic constants.

**Engineering priority:** 60fps on representative midrange phones where feasible, no input swallowing, limited simultaneous particles, pooled repeated objects, correct collision layers, graceful app suspend/resume, and no unnecessary network calls.

## 6. Quality gates (finish one before starting the next)

| Gate | Deliverable | Must be demonstrably true |
|---|---|---|
| G0 — foundation | Opens, controls and screen shell | Project launches without errors; touch input and back/pause controls work |
| G1 — fun prototype | One complete playable loop | Player can win/lose or complete creation; Retry/Continue works |
| G2 — usability | Polished HUD + clear feedback | New player understands controls; no invisible collision or dead buttons |
| G3 — retention | Actual persistent progression | A reward changes visible unlocked state after relaunch |
| G4 — release candidate | Content + QA + export readiness | Tests pass; no critical bugs; checked on mobile devices |

**Strict build rule:** Do not implement multiple milestones in one coding pass. If a quality gate fails, fix it before starting a new subsystem. A meaningful game loop outranks pretty menus.

## 7. Copy/paste prompts for your AI developer

**Use in order.** Paste exactly one prompt, inspect the diff/build/run, resolve all gate failures, and only then paste the next. The agent should never switch to another game from this collection until you deliberately begin a different project.

### Prompt G0 — Project scaffold and UX flow

> You are the lead engineer, game designer, mobile UX designer, and QA owner for **Skyhook Express**. Work ONLY on this game and ONLY on the milestone described here. Read `GAME_BLUEPRINT.md`, inspect the project, and list current working behavior and any regressions before coding. Do not claim a feature works without running an appropriate automated check and describing one manual touch-device check. No placeholder UI, dead buttons, fake save states, or invented assets. If a dependency or engine executable is unavailable, clearly say so and provide a reproducible verification method instead of claiming it passed.
>
> **Current milestone:** Project scaffold and UX flow.
>
> **Implement:** Create the Godot project, scene flow, input actions and simple visual blockout. Implement home and the main gameplay scene with visible interactive controls. Implement pause/back/resume and an on-screen debugging overlay for state transitions; no progression economy yet.
>
> **Acceptance evidence:** Launch from clean checkout, navigate home→play→pause→resume→home; no runtime errors or off-screen touch controls.
>
> **Engineering contract:** Keep game logic separate from UI views; make input and state transitions deterministic when possible; include inline scene comments only where useful; avoid speculative features. Return (1) files changed, (2) playable flow, (3) tests actually executed with pass/fail, (4) unresolved risks, and (5) the single next milestone. STOP after this milestone. Do not jump ahead.

### Prompt G1 — Playable vertical slice

> You are the lead engineer, game designer, mobile UX designer, and QA owner for **Skyhook Express**. Work ONLY on this game and ONLY on the milestone described here. Read `GAME_BLUEPRINT.md`, inspect the project, and list current working behavior and any regressions before coding. Do not claim a feature works without running an appropriate automated check and describing one manual touch-device check. No placeholder UI, dead buttons, fake save states, or invented assets. If a dependency or engine executable is unavailable, clearly say so and provide a reproducible verification method instead of claiming it passed.
>
> **Current milestone:** Playable vertical slice.
>
> **Implement:** Implement only the first slice: One procedural 8-rooftop loop with 3 anchor types, 1 parcel, street death, landing score, retry and persistent best score. Build the smallest complete game-state loop with win/fail and restart. Choose simple original stand-in art and tuned collision geometry. Add at least one headless test for state transitions.
>
> **Acceptance evidence:** Record a real 30–90 second playthrough demonstrating: hold while a reachable anchor is lit attaches only once. Show which tests ran; don't add extra worlds.
>
> **Engineering contract:** Keep game logic separate from UI views; make input and state transitions deterministic when possible; include inline scene comments only where useful; avoid speculative features. Return (1) files changed, (2) playable flow, (3) tests actually executed with pass/fail, (4) unresolved risks, and (5) the single next milestone. STOP after this milestone. Do not jump ahead.

### Prompt G2 — Art direction, accessibility and interaction polish

> You are the lead engineer, game designer, mobile UX designer, and QA owner for **Skyhook Express**. Work ONLY on this game and ONLY on the milestone described here. Read `GAME_BLUEPRINT.md`, inspect the project, and list current working behavior and any regressions before coding. Do not claim a feature works without running an appropriate automated check and describing one manual touch-device check. No placeholder UI, dead buttons, fake save states, or invented assets. If a dependency or engine executable is unavailable, clearly say so and provide a reproducible verification method instead of claiming it passed.
>
> **Current milestone:** Art direction, accessibility and interaction polish.
>
> **Implement:** Make the prototype feel like: Toy-like high-contrast towers, dusk gradients, chunky silhouettes, readable glowing anchors and flat shadows. Apply exact palette tokens (#14213D navy; #4DD5FF cyan; #FFB45E amber; #F7F8FC snow); correct thumb reach, safe areas, feedback, camera, readability, SFX toggles and reduced motion. Do not create unlock systems before controls are clean.
>
> **Acceptance evidence:** Demonstrate all controls on small/large aspect ratios, no HUD overlap, accurate touch hitboxes, sound and reduced-motion toggles.
>
> **Engineering contract:** Keep game logic separate from UI views; make input and state transitions deterministic when possible; include inline scene comments only where useful; avoid speculative features. Return (1) files changed, (2) playable flow, (3) tests actually executed with pass/fail, (4) unresolved risks, and (5) the single next milestone. STOP after this milestone. Do not jump ahead.

### Prompt G3 — Progression, save data and authored content

> You are the lead engineer, game designer, mobile UX designer, and QA owner for **Skyhook Express**. Work ONLY on this game and ONLY on the milestone described here. Read `GAME_BLUEPRINT.md`, inspect the project, and list current working behavior and any regressions before coding. Do not claim a feature works without running an appropriate automated check and describing one manual touch-device check. No placeholder UI, dead buttons, fake save states, or invented assets. If a dependency or engine executable is unavailable, clearly say so and provide a reproducible verification method instead of claiming it passed.
>
> **Current milestone:** Progression, save data and authored content.
>
> **Implement:** Implement: Bank delivery stamps to unlock neighborhoods, courier outfits, grappler skins; upgrades cosmetic in leaderboard mode. Add only this content: Three authored skyline chunks; two hazard types (billboard, drone); 3 delivery ring positions; 2 outfits; first 30-second tutorial. Use data-driven authored content and atomic versioned save; add resilient re-entry to a partially completed session.
>
> **Acceptance evidence:** Quit/relaunch and prove actual unlocks and settings persist; all rewards are awarded exactly once; all listed launch content accessible.
>
> **Engineering contract:** Keep game logic separate from UI views; make input and state transitions deterministic when possible; include inline scene comments only where useful; avoid speculative features. Return (1) files changed, (2) playable flow, (3) tests actually executed with pass/fail, (4) unresolved risks, and (5) the single next milestone. STOP after this milestone. Do not jump ahead.

### Prompt G4 — QA, performance and release build

> You are the lead engineer, game designer, mobile UX designer, and QA owner for **Skyhook Express**. Work ONLY on this game and ONLY on the milestone described here. Read `GAME_BLUEPRINT.md`, inspect the project, and list current working behavior and any regressions before coding. Do not claim a feature works without running an appropriate automated check and describing one manual touch-device check. No placeholder UI, dead buttons, fake save states, or invented assets. If a dependency or engine executable is unavailable, clearly say so and provide a reproducible verification method instead of claiming it passed.
>
> **Current milestone:** QA, performance and release build.
>
> **Implement:** Add automated checks for all of these game-specific invariants: Hold while a reachable anchor is lit attaches only once; releasing preserves tangential momentum; missing an anchor does not lock controls; falling triggers exactly one game-over; retry resets rope and combo; best score survives restart. Include randomized stress inputs and save-load tests. Create short reproducible manual test instructions for mobile and run the export preflight.
>
> **Acceptance evidence:** Test matrix and reproducible results provided, bugs fixed, no fake pass claims; Android debug export attempted where supported; iOS export steps stated accurately if not on macOS/Xcode.
>
> **Engineering contract:** Keep game logic separate from UI views; make input and state transitions deterministic when possible; include inline scene comments only where useful; avoid speculative features. Return (1) files changed, (2) playable flow, (3) tests actually executed with pass/fail, (4) unresolved risks, and (5) the single next milestone. STOP after this milestone. Do not jump ahead.

## 8. Concrete test plan — not optional

Each line below must become either an automated regression test or a reproducible manual test with screenshots/video where relevant. This is the **game-specific** minimum; add ordinary UI, persistence, performance and accessibility tests too.


- **T01:** Hold while a reachable anchor is lit attaches only once.

- **T02:** Releasing preserves tangential momentum.

- **T03:** Missing an anchor does not lock controls.

- **T04:** Falling triggers exactly one game-over.

- **T05:** Retry resets rope and combo.

- **T06:** Best score survives restart..


**Highest-risk edge cases:** Anchor flicker at screen edge; grappling twice during same press; speed spikes; physics tunneling; procedural gaps impossible to cross.

**Baseline universal regression matrix:** cold start; first tutorial; interruption/phone call; app background then resume; rapid double tapping; swipe offscreen; orientation/aspect mismatch; 30fps vs 60fps behavior; mute and reduced motion; no connectivity; invalid save file; full replay/reset; completion twice in one frame; launch on small screen. Only claim cases passed if actually run.

**Performance guardrails:** Use Godot Profiler on actual content; watch frame-time spikes, input latency, object churn and memory. Put heavy procedural generation or decorative particles behind frame budgets. Use headless engine tests for state rules, then real physical device tests for touch/graphics.

**Example commands** (choose installed `godot`/`godot4`; syntax may vary by installed Godot version):

```bash
godot --headless --path . --quit-after 10
godot --headless --path . --script res://tests/run_tests.gd
```

`tests/run_tests.gd` must actually be authored as a `SceneTree` headless runner with a nonzero exit status on failure. If the binary is missing, mark checks **NOT RUN**, not PASS. iOS exporting generally needs an appropriately provisioned macOS/Xcode environment; do not claim an App Store binary was produced without one.

## 9. Scope / safety / product integrity

- **MVP distribution:** Offline single-player, no account creation, no ads and no purchase flow. Only consider monetization *after* proving playability and retention in real playtests.
- **If eventually monetized:** Prefer clearly disclosed cosmetics or full-game purchases over energy gates, manipulated countdowns and pay-to-win. Respect platform policies, local laws and audience protections.
- **Privacy:** Do not collect identifiers or analytics by default. Any later telemetry needs a clear privacy design and appropriate consent. Save data should remain local for MVP.
- **Fairness:** Show why an attempt failed, avoid random unavoidable obstacles, give a retry path, and keep rewards understandable.
- **Children:** Keep controls inclusive for younger casual players if appropriate, but do not position this as a certified child-directed product without a dedicated compliance review.

## 10. Definition of done

- [ ] From clean launch, new player can start without external setup and understand the action.
- [ ] Core loop works from input to scored/completed result.
- [ ] Signature mechanic and delight moment are present and actually triggered.
- [ ] On-screen UI is visually coherent and usable with one/two thumbs as specified.
- [ ] No inert buttons or fake locked content; navigation and pause/resume work.
- [ ] Progress survives app restart, and duplicate-reward exploits are blocked.
- [ ] Every game-specific test above has reproducible pass evidence.
- [ ] No crashes or showstoppers in a 20-minute repetitive input soak test.
- [ ] Engine project and mobile export instructions are checked into repository.
- [ ] Remaining bugs are prioritized P0/P1/P2 and visible rather than concealed.

## 11. Builder handoff / exact first instruction

Copy this into your coding agent **before** Prompt G0:

> Build **Skyhook Express** as a standalone original mobile game using Godot 4.x and GDScript. Treat this full markdown file as the source of truth and keep a copy at repository root as `GAME_BLUEPRINT.md`. We will work on this single game, one milestone at a time, prioritizing functional quality, clear controls, beautiful but efficient mobile UI, and test evidence. First audit the workspace and propose a scene tree, file structure, state model, first playable slice, top three technical risks and G0 acceptance plan. Do not write G1–G4 features yet. Ask only about blockers that prevent the G0 implementation. Once G0 is finished, stop and report exactly what runs, what does not, and how it was tested.

---

**Original concept brief; no claim of market validation or uniqueness/exclusivity.** Validate actual fun with playtests before scaling production.
