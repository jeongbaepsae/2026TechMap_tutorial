# YachtDice

A solo and SharePlay Yacht Dice game for visionOS built with SwiftUI, RealityKit, and TabletopKit.

This repository also contains a DocC tutorial collection that teaches TabletopKit fundamentals by building the game step by step.

## DocC tutorial

The Documentation Catalog is located at:

```text
YachtDice/YachtDice.docc/
```

The tutorial collection contains nine lessons:

1. Create a volumetric Tabletop app
2. Build a TabletopKit tabletop
3. Add five dice as equipment
4. Toss dice with `TabletopInteraction`
5. Read dice results and limit a turn to three rolls
6. Hold dice and exclude them from the next toss
7. Calculate Yacht scores with pure Swift
8. Record scores and assemble the score sheet UI
9. Calculate the Numbers bonus and finish the game UI with ornaments

In Xcode, choose **Product > Build Documentation** to open the tutorials in the Developer Documentation window.

## GitHub Pages

This project includes `.github/workflows/deploy-docc.yml`.

On GitHub:

1. Open **Settings > Pages**.
2. Set **Source** to **GitHub Actions**.
3. Push the project to the `main` branch.

The workflow builds the visionOS app documentation with `xcodebuild docbuild`, sets `DOCC_HOSTING_BASE_PATH` to the repository name, and deploys the resulting static DocC archive with GitHub Pages Actions.

You can also build the static site locally on a Mac with Xcode installed:

```bash
./Scripts/build-docc.sh YachtDice
```

The generated site is written to `.docc-build/site`.

## Project structure

- `Equipment/`: TabletopKit equipment and 3D die appearance
- `Interaction/`: Cup grasp, shake detection, and automatic pouring
- `Scoring/`: Yacht categories, score calculation, score sheet, and bonus rules
- `Support/`: Game coordination and sample-derived helpers
- `Views/Components/`: Reusable SwiftUI components
- `Views/ScoreSheet/`: Score sheet UI components
- `YachtDice.docc/`: DocC articles, tutorials, tutorial code snapshots, and resources

## Compact tray and hand-grab cup

The game uses the delivered `yacht/yacht_cup`, `yacht/yacht_tray`, and `dice/D6` USDZ assets. The cup/die retain their authored metre scale (about 9.5 cm high / 2 cm dice). The tray is 22.5 cm wide: horizontal scale 1.25, original vertical scale. Its system-blue felt is aligned to y = 0; the five modeled pockets face away from the player. The cup starts beside the tray.

- Tap a 3D die on the tray or in a pocket, or select it in the results panel, to toggle holding. Direct die pickup/toss interactions are disabled; rolling uses the cup. It moves to its own pocket, preserving its face and score. Selecting it again restores its previous table pose. Held dice stay in their pockets during rerolls. Recording a score or restarting empties the pockets.
- Open the gear beside the cup instruction, choose **손으로 잡기**, and allow hand tracking. The board stays in its volumetric window; the mixed immersive space only supplies ARKit tracking. There is always exactly one TabletopKit renderer. All score controls remain in the volume. Restart uses inline confirmation buttons rather than a modal presentation.
- Bring either hand beside the cup and wrap the fingers around it. Two fingers among middle/ring/little must bend for 0.10 seconds. Both knuckle bending and finger curl count. A thumb/index pinch does not count as a custom grasp, but the cup now also supports the system pinch interaction as a separate fallback. Hold the pinch and shake; after all three marks fill, either pause or release to pour. Releasing before the third mark cancels. The automatic pour runs in a separate programmatic interaction so ending the pinch cannot discard its dice outcomes. Pinch does not require ARKit permission or hand mode. Both input paths share one roll lock. Occluded joint estimates are accepted while the whole hand anchor is tracked, following Apple’s custom gesture guidance. Invalid/nonfinite joint geometry is rejected. Individual `HandSkeleton.Joint.isTracked` values are diagnostic only.
- Shake until the three progress marks fill, then pause for about **0.45 seconds** or open the hand/release the pinch. The rest area tolerates 2.5 cm of hand drift; an armed grasp remains valid when the fingers relax slightly. The cup automatically tips toward the felt. Opening the hand before three marks cancels without using a roll. Tracking interruption is distinct from intentional release and never starts a pour. Short tracking gaps freeze input; a gap over 0.6 seconds cancels. Open the hand before another pickup. Uncertain grip samples never trigger an automatic pour.

ARKit poses are converted from immersive coordinates into the volume's current coordinates using `root.transformMatrix(relativeTo: .immersiveSpace)` on each sample. A missing conversion is treated as unavailable input, never as an identity transform. Opening/closing hand mode does not move/reparent the tabletop or replace its renderer. Hand tracking runs for the immersive view lifetime, not only its `.active` scene phase: focusing the volume must not stop the session. ARKit provider pause/resume is observed; the session stops when the space closes. The volume can still be positioned with its system window controls.

The player-facing cup demo button has been removed. Debug-only launch arguments exercise the shake/rest detector and TabletopKit physics in Simulator. Raw hand tracking requires a physical Vision Pro. The panel shows brief play instructions and actionable hand-mode errors; detailed tracking information remains in debug logs. Real hand grip sensitivity still needs device verification. Internal dice motion is a constrained visual rattle; released dice use TabletopKit physics.

Run **Product > Test** using the shared `YachtDice` scheme. Debug launch arguments:

- `--cup-demo`: one automatic roll.
- `--hand-input-demo`: synthetic hand input, cancellation, hold, and restart.
- `--mode-cycle-smoke`: three open/close cycles with transform/coordinate checks, followed by a roll.
- `--rack-demo`: roll and place two dice into the modeled pockets.
- `--layout-smoke`: log the loaded root/children, bounds, and visibility for display diagnosis.
- `--cup-release-demo`: release as soon as three marks fill, before any rest period.
- `--cup-handoff-demo`: exercise the real interaction end/start boundary used by the pinch-to-automatic-pour handoff.

Implementation: `HandCupController.swift` / `HandGrasp.swift` (tracking, transforms, grip), `CupMotionTracker.swift` / `CupInteraction.swift` (shake and pour), `HoldRack.swift` (pocket layout), `RoundTabletop.swift` (model scale and playing area). `NSHandsTrackingUsageDescription` declares the hand permission.

Diagnostics: `CUP_DEMO_FINISHED completion=submitted` indicates physics finished and queued the shared completion. `ROLL_CONFIRMED` reports the committed roll count and dice values. Telemetry/network/MaterialX system warnings alone do not identify an interaction failure. The previous `Presentations are not currently supported in Immersive contexts` warning came from presenting UI in immersive attachments; those attachments and the modal restart dialog have been removed.

## Sample code attribution

This is an independent Yacht Dice app, but its initial TabletopKit equipment setup, toss interaction, and face-mapping structure were adapted in part from Apple’s sample **“Simulating dice rolls as a component for your game.”** The Yacht rules, hold mechanic, scoring system, bonus calculation, game flow, and game UI were implemented for this project.

Apple-derived source files retain attribution comments and remain subject to the Apple Sample Code License.

The die model (`dice/D6.usdz`), the dice cup, and the dice tray were modeled in Blender for this project and are not assets from the Apple sample. Their sources are in `Design/blender/`.

- Apple sample: https://developer.apple.com/documentation/tabletopkit/simulating-dice-rolls-as-a-component-for-your-game
- Apple Sample Code License: https://developer.apple.com/support/downloads/terms/apple-sample-code/Apple-Sample-Code-License.pdf

## Documentation references

- Swift-DocC: https://www.swift.org/documentation/docc/
- GitHub Pages custom workflows: https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages
## DocC Tutorial

`YachtDice.docc` is written for developers who are new to visionOS TabletopKit. The tutorial intentionally adds one concept at a time: volume → RealityKit root → tabletop → seat → one die → five dice → interaction → game rules → scoring.

### Hand input diagnostics

The single panel below the tray combines dice results, hold toggles, cup shake progress, and hand-mode controls. Technical tracking status is omitted from the player UI; actionable permission/start errors are shown when needed. Debug logs use `HAND_INPUT_PROVIDER`, `HAND_INPUT_SAMPLE`, `HAND_INPUT_NO_ANCHOR_UPDATES`, `HAND_INPUT_GRABBED`, and `CUP_GRASP_*` / `CUP_PINCH_*`. Per-hand samples are limited to one per second and contain aggregate diagnostics, not raw joint poses.

Apple explicitly recommends not rejecting occluded joints using `Joint.isTracked` in custom gestures: https://developer.apple.com/documentation/arkit/handskeleton/joint/istracked

### Pour completion

Three marks means the roll is armed, not yet scored. `READY` → `POUR_ARMED` (or `HANDOFF_TO_AUTOMATIC_POUR`) → `POUR` → `OUTCOMES received=N/N` → `FINISHED` distinguishes stopping, release, physical outcome delivery, and score commit. A native pinch hands ownership to a programmatic pour while retaining the roll lock and the original pre-pickup states. New Game/scene exit cancels that pending continuation; late callbacks cannot commit a roll. After queuing the dice tosses, the programmatic interaction calls `end()` to start the simulation. Outcomes update the dice before the final ended callback commits the roll; waiting for outcomes before calling `end()` would stall the simulation.

### Comfort and presentation

visionOS ignores `defaultWindowPlacement` on the first window. A small launch window now opens the value-identified game window automatically, then dismisses itself when the game appears. The second window uses `.utilityPanel`, bringing the board and both ornaments together into reach. The game window suppresses direct default launching and restoration of the previous distant window; repeated opens reuse the `main` value. The game root remains at z = 0 to avoid the previous clipping regression. The final distance is chosen by visionOS and can be adjusted with the system window handle.

Both imported `Red_Felt` materials (tray and cup lining) use `UIColor.systemBlue` through `YachtAppearance`, retaining roughness and the dark exteriors. Panel dice have visible rounded tiles; their interaction and hover shapes use the same 12 pt corners. Score rows use matching rounded hover shapes, and the hand button uses the system rounded-rectangle button shape. No 3D input geometry was changed for this UI shape adjustment.

References: https://developer.apple.com/documentation/swiftui/scene/defaultwindowplacement(_:) and https://developer.apple.com/documentation/swiftui/scene/restorationbehavior(_:)

The bottom result/control ornament anchors its bottom edge to `.scene(.bottomFront)` with `contentAlignment: .bottom`. A 16 pt bottom inset outside the glass separates it from the system window controls. The game scene requests visible system overlays; the game model root is unchanged.


## SharePlay integration

Use the SharePlay button in the results panel to share the game. Up to four seated players take turns, each with a separate score sheet. Only the current player can grab the cup, hold dice, or record a score. Recording a score releases the held dice and advances to the next unfinished player.

Roll ownership, roll count, holds, scores, and restart generation are TabletopKit shared state. Cup pickup waits for queued hold changes before loading dice. Custom actions update both the hold mask and equipment parent, so other participants see the same pocket layout. Restart invalidates old roll completions; leaving hand mode on a spectator device does not cancel the current player's roll. If the active player leaves, the remaining players recover the turn and release its roll lock. This integration uses TabletopKit game version 4; all participants need the same app build.

The on-screen hot-seat debug bar is removed. Local turn testing remains available with the Debug launch argument `-HotSeatPlayers 2`. `--shareplay-smoke` exercises two local players through real cup physics, holding, separate scoring, and return of the turn. This is not a network SharePlay test. The existing `--cup-release-demo` and `--cup-handoff-demo` cover release and automatic-pour handoff.

Before an exhibition or distribution, use two Vision Pro devices and FaceTime to verify invitation/joining, remote cup/dice movement, hold/release, scores and turn changes, restart during a roll, participant departure, and rejoining. Physical hand tracking and network session behavior cannot be certified by the Simulator/hot-seat checks.


## End-of-game results and stable controls

Completing every seated player's score sheet opens a separate results window. Solo play shows the final total; multiplayer shows the local player's win/loss, rank, total, and the full leaderboard. Tied scores share a rank (for example, 1, 1, 3); tied leaders share the victory. Hot-seat testing shows the leaderboard without identifying one simulated player as the local user.

The completed result is retained when participants leave, and cleared by a shared restart or a rollback that invalidates the final scores. Close it with “점수판 보기” and reopen it with “결과 보기” in the score sheet. “새 게임” immediately returns to the game window, then processes the shared reset with input locked until the reset action is applied. The results window fits its content, with equal-sized actions and a primary-colored New Game button.

The compact lower panel keeps the dice title on the left and its selection guidance aligned to the right. Turn information, roll count, and total share the footer. Matching 44 pt SharePlay and settings buttons sit beside the cup instruction. All three shake-meter bars stay visible, including idle states. The panel has 24 pt horizontal and 20 pt vertical padding while preserving a stable height across play states. Hand-mode controls and actionable errors are in the gear popover; an orange gear badge indicates an error. Successfully changing hand mode closes the popover. A confirmed die hold plays the existing short dice clatter from that die, once per hold; release, rejected input, and snapshot refresh do not replay it. The same feedback path handles SharePlay hold actions.

Debug launch arguments `--results-smoke` and `--results-solo-smoke` exercise cup physics, panel states, and automatic four-player/solo result presentation. `RESULTS_PANEL_SIZE` logs geometry changes and `RESULT_WINDOW_OPENED` confirms presentation. Add `--restart-from-results` to exercise the same restart handler as the result button and check `RESULTS_SMOKE_RESTART_PASSED`. These checks do not replace a two-device SharePlay session test.

Debug argument `--settings-smoke` opens the settings popover; combine it with `--rack-demo` to verify two confirmed holds and `DIE_HOLD_SOUND` playback calls.


### SharePlay connection feedback

The SharePlay icon beside settings opens a compact connection popover. It explains installing the same build and connecting over FaceTime or nearby sharing first. `GroupStateObserver` enables the start action only when sharing is available; `activate()` failures are displayed instead of silently returning to the game. An unanswered activation gets a retry message after 20 seconds.

Connection state and participant count come from `GroupSession`, independently of local hot-seat testing. The popover distinguishes starting, waiting for another participant, connected, and ended sessions, and displays session/game-join errors. The toolbar icon turns blue while connected and orange when attention is needed, without changing the bottom panel height. Leaving affects only the local participant. Hot-seat testing must be off before starting SharePlay; incoming sessions also turn it off.

`--shareplay-status-smoke` opens the connection popover in Simulator. State tests cover activation failure, late responses, session replacement, and participant departure; these do not establish two-device network success.


### Cup position

The cup starts on the player's right. Settings → 컵 위치 selects left or right and saves the preference on this device. Placement cannot change during pickup, shaking, pouring, or a pending move. Rolls, cancellation, score entry, and New Game return the cup to its selected dock.

In SharePlay the single shared cup moves beside the active player's seat, using that player's saved preference. The dock is 18 cm to the selected side and 16.5 cm toward the active seat from the board center (15 cm closer than before). The cup has no readiness light; readiness remains visible in the bottom panel. Other players' preferences wait for their turn. The dock pose is rotated into that seat's frame and synchronized through a validated custom action; local rendering is not offset independently. Hot-seat keeps the front-facing dock for every simulated player. Shared game version 4 includes participant-relative cup headings and deterministic turn recovery; all participants must install this build.


### Language and branding

The displayed app/SharePlay name is **LEGEND DICE**; bundle and activity identifiers remain stable. Settings → Language offers System Settings (default), 한국어, and English. The device-local choice persists and updates all open game/result views without recreating the game. Korean and English app copy lives in `YachtDice/ko.lproj/Localizable.strings` and `YachtDice/en.lproj/Localizable.strings`. `InfoPlist.strings` localizes the system hand-tracking permission explanation; system-owned dialogs follow the system/app OS language, not this in-app override.

GroupActivities Participant provides a session identifier, not an Apple Account/FaceTime display name. No new sign-in, entitlement, or name entry is added. The app consistently uses localized You/Player N labels, including turn instructions and final standings. Finished results retain scores but resolve fallback player names and ranks at display time, so switching languages never leaves old-language names behind.

Korean copy uses 통, 선택, 새 게임, 나, and 손 사용 consistently. SharePlay errors store message keys and render translated recovery advice; raw system errors stay in debug diagnostics to avoid mixing device-language errors into the selected app language.

Debug launch `--settings-smoke --language-switch-smoke` switches Korean → English with settings open, restores the original preference, and logs whether the game generation/roll count stayed intact.


### SharePlay join recovery

Version 3 removes live seat/player queries from `RecoverTurnAction.validate`: joining peers can replay this action while their player list is still empty. Recovery now validates the shared generation and previous turn; the sender checks which player has left before submitting it. Both devices must install the current version 4 of the game rules.

GroupSession participation alone no longer unlocks gameplay. The UI shows game synchronization until all expected seats and the local seat are assigned, then shows player score tabs and player count/turn status. `SharePlayNetworkTests` exchanges real TabletopKit protocol messages between two independent games in memory and verifies history replay, different seats, shared rolls, scores, and turn handoff. Physical SharePlay/spatial Persona behavior still requires two-device validation.

Cup availability uses a low-intensity neutral shimmer, preserving the original blue lining and dark shell rather than tinting the entire cup blue.


### Cup side for nearby participants

A nearby participant's physical position can differ from their assigned TabletopKit seat. `ParticipantPlacement` maps `SystemCoordinator.ParticipantState.pose` into the table frame using the assigned spatial seat and the matching TabletopKit seat. Cup left/right is based on that position around the board, independent of where the person looks. The active player's heading is quantized to degrees and shared via `cupDockHeading`; all devices use it for placement, cancel, and restart. Missing spatial data falls back to the assigned seat. Hot-seat retains the front-facing view.

The system updates these poses at session/seat changes and recentering, not continuously. After physically moving to another side of the board, recenter with the Digital Crown. Placement changes wait until the player's turn and do not move a cup during a roll. Version 4 requires updating both devices before reconnecting.
