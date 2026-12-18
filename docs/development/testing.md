# Release Testing Checklist

Add or update the relevant case whenever a feature or bug fix lands, and keep
it while that behavior exists. Update or remove the case when the behavior is
intentionally changed or removed.

Execute this full checklist only when preparing a Pomodoro release. It does not
replace `swift test`, which must still run after every code change. The matrix
below is the pre-release gate for behavior that is not exhaustively covered by
automated tests.

## Release record

- Version: 0.5.3
- Build: 29
- Channel: stable
- Tester: design review Jaylen for the flame glyph at 11 pt semibold;
  independent acceptance VJ at `8f55dcc` (PR #45), including real menu-bar
  captures on a 1x display; release preparation Ops/CI (Embiid)
- Date: 2026-12-12
- macOS version: 27.2.1 (26B131)
- Scope: everything since `v0.5.2` (2 commits).
  - PR #45 `8f55dcc` (use the outline flame as the Focus glyph; design review
    PASS, independent acceptance PASS) merged as `c0ddbda`. The Focus center
    glyph in the menu-bar dial becomes the SF Symbols `flame` outline at 11 pt
    semibold; both break glyphs stay `cup.and.saucer`, and the arc, the minutes
    label, pause/resume, and the accessibility label/value are unchanged.
  - PR #44 `b9cbb4b` docs(release): record 0.5.2 and the pull-request bump flow.
- Release bump: `./scripts/bump-version.sh patch` (0.5.2/28 -> 0.5.3/29). This
  is a patch release for a completed feature change; see the recorded decision
  exceptions in [`release-runbook.md`](release-runbook.md).
- Release PR: #46 `release: prepare 0.5.3 (29)`, CI run `48993790281` — `test`
  and `localization` SUCCESS, `app-bundle` skipped on a pull request. Squash
  merged as `2ae57c1`, whose tree hash equals the locally verified commit
  `afcf36d` (`98e531f1770262fe35c9eb10aadf68dbf7493710`).
- Candidate CI: PR #45 run `48989684889` at `8f55dcc` — `test` and
  `localization` SUCCESS, `app-bundle` skipped. Post-merge run `48993663637` on
  `c0ddbda`: `test`, `localization`, `app-bundle` all SUCCESS.
- Tag: annotated `v0.5.3`, tag object
  `67c14c1e2b1e85793e37de4fe203f36bd50e56e7`, peeling to
  `2ae57c1765d62d4f533943b924cfecdb198cd3d8` — the merged bump commit, on
  `main`.
- Localization review: team internal cross-review, no external native-speaker
  certification.
- Automated gate: at the bump commit, `swift test` passed 200/200 (118
  `PomodoroTests` + 82 `PomodoroCoreTests`). `./scripts/build-app.sh debug`
  passed catalog installation, signing, and entitlement checks. `UNIVERSAL=1
  CONFIG=release ./scripts/package-dmg.sh` produced `Version 0.5.3 (29)`,
  universal (`x86_64 arm64`); `codesign --verify --deep --strict` passed
  (ad-hoc); both SHA-256 checks, `unzip -t`, and `hdiutil verify` passed.
  `check-localizations.swift` reported 934 values across 6 locales.
- Release run `48994396448`: `preflight` 9 s and `build` 1 m 39 s SUCCESS. The
  first `publish` attempt was approved at 15:59:33, never received a macOS
  runner, and was cancelled at 16:14:33 with the deployment in `error`; GitHub
  annotated the run with "Due to capacity constraints, jobs targeting macOS
  arm64 runners may experience longer queue times." Only the `publish` job was
  rerun, the owner approved the new attempt, and it published at 16:17:10.
  `build` was never rerun, so the artifact and digests are the recorded ones.
- Published artifacts, all public URLs 200: `Pomodoro.dmg`
  `1ab9c9830a602ddbfe6b82803106c66b751c46bdb509b611a667665b69cb05fe`,
  `Pomodoro-0.5.3.zip`
  `867bed9a841f260b4b38e93319ab77cb8248787ff1d444cfa46c459987423c11`,
  `appcast.xml`
  `44ba219fd58603986c10b1843da97e3344b1da44e1e1ecdf7437ecc68a70c4f6`. The DMG
  digest equals `RELEASE_APPROVED_DIGEST`; both EdDSA signatures verify against
  `SUPublicEDKey` (the enclosure over the ZIP, the feed signature over the
  appcast prefix); `build-info.txt` records tag object `67c14c1…`, peeled
  `2ae57c1…`, main snapshot `2ae57c1…`, and `SIGNING_KIND=adhoc`. The
  appcast is version 29 / 0.5.3 with no `<sparkle:channel>` element,
  `releases/latest` serves it byte-identically, and the rolling `beta` release
  was updated to the same appcast.
- Signing exception: ad-hoc stable release under the 2026-12-06 owner-approved
  policy, restated for this release by the owner through the release handoff.
  `gh secret list` shows only `SPARKLE_PRIVATE_KEY`; the app and the disk image
  are neither notarized nor stapled, and the notes and workflow summary say
  `Signing: ad-hoc` only.
- Carried items: this release closed none of the items in
  [Open carried items](#open-carried-items) below and added none. The manual
  checklist sections were not re-executed by release preparation; the behaviour
  evidence is VJ's acceptance at `8f55dcc` (real menu-bar captures in idle,
  running, paused, resumed, completed, and both break states, in an isolated
  copy with bundle id `com.hb.pomodoro.focusflame`) plus the automated tests.
- Screenshots: `docs/assets/readme` was not touched. The menu-bar glyph is not
  part of the popover captures, and the popover rendering did not change in this
  release.
- Exceptions: the feature shipped as a patch release by owner decision; no
  external native-speaker certification; the carried items above.

## Open carried items

Items raised by earlier releases that are still open. Carry this list forward
when the release record is rewritten; remove an item only when a release
verifies it closed, and name that release.

- 2x display rendering not measured; the host has a single 1x display. (0.5.1)
- CJK and Japanese dial number centre reads 245.5-247.5 px because of the
  caption's 7 px line height, and Light `READY` contrast is about 4.16:1 against
  the 4.5:1 small-text guideline; both are pre-existing and out of scope so far.
  (0.5.1)
- Nothing automatically ties the `LICENSE.txt` duration text to the WAV headers;
  the packaged files were checked by hand. (0.5.1, PR #32)
- The Clock alarm's last ~1.5 s reading into the next phase was not captured,
  and no test encodes the 3.65 s uncapped negative case; the ring length comes
  from the file headers and the 2.0 s cap. (0.5.1, PR #34)
- The 1280x800 clamp is unit-tested (775 -> 759) but was not exercised on a
  physical 1280x800 display. (0.5.1, PR #31)
- Popover focus order is recorded as accessibility navigation order
  (`AXChildrenInNavigationOrder`), not as a Tab-key walk; the non-activating
  popover is not the key window while the app is in the background. (0.5.1)
- The standalone Full Keyboard Access path is not measured; Tab/Space was
  measured only for the Reset control under ordinary keyboard navigation.
  (0.5.2)
- VoiceOver speech audibility is not measured because there is no loopback
  recording environment; activation and the exactly-once announcement are
  verified in a real window. (0.5.2)

## Before tagging

### Automated checks

- [ ] The latest `CI` workflow run on `main` is green.
- [ ] `swift test` passes with no failures.
- [ ] `./scripts/build-app.sh debug` passes, including String Catalog
      validation, signing, entitlement verification, and resource installation.
- [ ] `Resources/Info.plist` contains the intended
      `CFBundleShortVersionString` and `CFBundleVersion`.
- [ ] `Package.resolved` is committed and matches `Package.swift`.
- [ ] The `Release` run was approved by the product owner at the `release`
      environment gate.

### Timer and rhythm

- [ ] The menu bar right-click menu shows today's focused minutes and completed
      pomodoros below the timer actions. Sessions belong to the local date when
      they ended. Early-ended and untasked sessions contribute time, only natural
      completions contribute to the count, and a session counts once. A failed
      history read hides the summary. The line updates when the menu is reopened.
- [ ] In Focus Ready, the footer shows the upcoming round and estimated end
      time using the configured Focus duration. Leave the popover open across a
      minute boundary and reopen it after a minute has passed while closed.
      The estimate follows the clock and the dial stays ready. Verify the line
      fits in all six languages. Editing shows its save or clear hint instead,
      and Short and Long Break Ready show no Focus round. On round four, Start
      shows the actual end time and the long-break hint.
- [ ] Starting a focus uses an absolute end date and displays the full duration.
- [ ] Pause freezes the remaining time; resume schedules the remaining time.
- [ ] The dial plaque renders only the centered tabular readout (no inner
      caption) across Ready, Running, Paused, and Completion states, and the
      60-division ring distinguishes 4 quarter divisions, 8 every-fifth
      divisions, and 48 single divisions in both Light and Black themes
      (including Increased Contrast).
- [ ] While paused, the card title names the paused phase (Focus, Short break,
      or Long break) and the status row shows only the remaining time in all six
      languages without clipping or shifting controls.
- [ ] The 5 Hz ticker runs only while an interval is running: Start, Resume,
      launch/activation, and wake with a running interval start exactly one
      ticker; Pause, completion with Auto-start off, End/Done/Skip to a ready
      screen, and idle stop it; repeated activation or wake never creates a
      second ticker.
- [ ] Pausing at zero completes the interval once without double-counting.
- [ ] Natural completion increments the focus count and moves the popover to the
      recommended break ready to start while Auto-start break is off.
- [ ] The focus-completion screen shows the recommended configured short or
      long break, its duration on the dial with `READY`, and a Start action; no
      countdown starts.
- [ ] Auto-start break defaults off, survives relaunch, older state files without
      the field load as off, and an explicit on choice is preserved.
- [ ] With Auto-start break on, a natural focus completion goes directly from
      the focus-running screen to the running break screen; no completion or
      break-ready screen flashes.
- [ ] The auto-started break's countdown stays at full during the chime and
      begins decreasing after the chime; with the chime off it decreases
      immediately.
- [ ] Pause and End work during the chime hold; disabling Auto-start break
      during the hold does not stop the running break.
- [ ] Auto-start break selects the long break on the last Focus of each
      cycle, including an early end. With interval 1 every Focus starts a long break.
- [ ] With Auto-start break on, an early-ended Focus goes directly to the
      running recommended break; with it off, the break-ready screen waits.
- [ ] With Auto-start focus off, a completed break waits for Start focus;
      Auto-start break alone does not start it.
- [ ] Auto-start focus defaults off, survives relaunch, older state files
      without the field load as off, and an explicit on choice is preserved.
- [ ] With Auto-start focus on, a natural break completion goes directly from
      the break-running screen to the running focus screen; no focus-ready or
      completion screen flashes.
- [ ] The auto-started focus's countdown stays at full during the break chime
      and begins decreasing after the chime; with the chime off it decreases
      immediately.
- [ ] Pause and End work during the focus chime hold; disabling Auto-start
      pomodoro during the hold does not stop the running focus.
- [ ] Auto-start focus does not start a break.
- [ ] An expired break restored at launch shows the focus-ready screen instead
      of starting retroactively.
- [ ] With both Auto-start break and Auto-start focus on, the focus-to-break
      and break-to-focus cycle continues with the correct durations.
- [ ] Enabling Auto-start focus while a break runs applies to that
      completion; enabling it on the completed focus-ready screen does not
      retroactively start the focus.
- [ ] Enabling Auto-start break while focus runs applies to that completion;
      enabling it on the completed ready screen does not retroactively start
      the break.
- [ ] Ending a Focus early advances the cycle without counting a natural
      completion. By default Focus 1–3 lead to Short Break and 4 to Long Break.
- [ ] Ending a Short or Long Break early goes to the next Focus rather than
      returning to the ended break's ready screen.
- [ ] Ending either interval requires no confirmation.
- [ ] With the matching Auto-start setting off, the next interval waits on its
      ready screen. With it on, the next interval's running screen appears
      immediately and its countdown stays at full for one second before
      starting, even when the completion chime is off.
- [ ] Ending an interval plays that phase's completion chime when enabled,
      cancels the old pending notification, emits no extra foreground system
      notification, and schedules the next interval's notification only when
      it starts automatically.
- [ ] Long Break interval defaults to 4 on new installs and upgrades. The
      menu offers 1–10 in order, checks only the saved choice, supports keyboard
      selection and Escape, and announces its value and help in all six languages.
      Changing only the interval leaves the minutes reset hidden. Resetting
      minutes and relaunching preserve the interval.
- [ ] After two Focus sessions, changing 4 to 3, 2 or 1 keeps the offered short
      break and gives a long break after the next Focus, even across relaunch.
      Changing 4 to 2 then 5 shows round 3/5. Increasing the interval after a
      long break is offered preserves the offer and starts the next cycle at 1.
- [ ] Changing the interval preserves running and paused time. At interval 10
      with auto-start off, end nine Focus and short break pairs early. Check
      round 10 of 10 fits in the idle and running footers and leads to Long Break.
- [ ] Declining an offered long break with `Done for now` resets the rhythm
      before the next focus.
- [ ] Completing a break moves the popover to the configured focus ready
      screen with a `Start` action; no countdown starts.
- [ ] Starting a short or long break from idle uses the configured break
      duration and preserves the completed focus count and rhythm.

### Configurable durations

- [ ] TIMER shows the unit in parentheses beside its heading. The three
      fields show bare numbers, including 180, without clipping during editing.
      Spacing separates the duration block from the Auto-start rows.
- [ ] A new install and an older state file without durations show 25/5/15.
- [ ] Clicking a duration value anywhere in its plaque focuses and selects it,
      including the first click near the top or bottom edge, so typing starts
      immediately. Each typed digit applies immediately without leaving the
      field, and the idle timer reflects the new length while the field still
      has focus. Enter or leaving the field ends editing, empty input reverts,
      and values outside 1–180 apply clamped and settle to 1 or 180.
- [ ] Minus and plus buttons flank each editable number, adjust by one minute,
      disable at 1 and 180, save immediately at rest, and commit an active
      draft before stepping.
- [ ] Duration changes survive relaunch; a partial durations object uses
      per-field defaults.
- [ ] The three columns align and the value fits in English, Simplified
      Chinese, Traditional Chinese, and Japanese in both themes.
- [ ] VoiceOver can read, enter, and commit each duration field.
- [ ] A focus started after changing the focus length uses the new length; the
      idle dial, primary label, and accessibility value match it.
- [ ] Direct short and long breaks use their configured lengths.
- [ ] The recommended break, end-of-cycle long break, completion offer, and
      auto-start paths use the configured lengths.
- [ ] Editing a duration while an interval runs or is paused leaves the active
      interval untouched; the next interval uses the new length.
- [ ] The menu-bar countdown reflects the actual active interval after a
      duration change.
- [ ] With any of the three lengths changed, Reset to default appears about 12
      points after the TIMER heading in smaller secondary type; with
      all three at default it is absent and the header row keeps the same
      height, so nothing below it moves.
- [ ] Reset to default restores 25/5/15 in one save, hides itself, and the
      restored values survive relaunch. A second activation, or a launch that
      already loads the defaults, does nothing and never flashes the control.
- [ ] Reset to default while an interval runs or is paused leaves that
      interval's remaining time and end date intact; the next interval uses the
      restored defaults.
- [ ] Keyboard activation of Reset to default moves focus to the Focus
      duration control, and VoiceOver announces that all three lengths were
      restored.
- [ ] Reset to default works in all six languages and both themes, and moves
      under the heading instead of clipping when text is enlarged. In that
      two-line fallback, hiding the control after reset still reserves the
      second line, so Focus, Auto-start break and the footer do not move; the
      hidden slot is not focusable, is not in the accessibility tree, and has
      no empty label read out.

### Restoration and wake recovery

- [ ] Relaunching during a running interval restores the correct remaining time.
- [ ] Relaunching after the interval expired completes it exactly once.
- [ ] Relaunching after an expired focus with Auto-start break on shows the
      break-ready screen instead of starting a break retroactively.
- [ ] Relaunching a paused interval preserves its stored remainder.
- [ ] Sleep/wake recovery completes an expired interval only once.
- [ ] Moving the system clock backwards does not extend an interval past its
      total duration.

### Persistence

- [ ] A missing state file is treated as first run.
- [ ] A partial state file uses defaults for missing fields.
- [ ] A corrupt state file is backed up and the app recovers with a clear message.
- [ ] Recovery still reports a reset when the backup cannot be written.
- [ ] Timer state and preferences survive a normal quit and relaunch.
- [ ] A next-phase ready screen reached by ending an interval is not persisted:
      relaunching while it waits returns to Focus ready. Running and paused
      intervals still restore normally.

### Popover and menu bar

- [ ] Idle, running, paused, completed, and break states render correctly.
- [ ] The completion screen shows the next interval's duration with `READY`, not
      `00:00` with `COMPLETE`.
- [ ] The completion ambient light follows the next interval: break offer sage
      or brass, focus offer tomato; starting the offered interval keeps that
      pose.
- [ ] The completion primary starts the offered break or focus and schedules
      its notification; `Done for now` returns to idle.
- [ ] The mode dots and arrows appear only while idle and are hidden while any
      interval is running, paused, or completed.
- [ ] Selecting a break dot and pressing Start begins the existing break
      state, menu-bar treatment, notification, and completion flow.
- [ ] The idle mode dots and arrows select Focus, Short break, and Long break
      using the configured lengths; the primary starts the selected mode.
- [ ] Ending a short or long break early advances to Focus ready, or to a
      running Focus when Auto-start focus is on. It does not return to the
      ended break's ready screen.
- [ ] In Japanese, switching Focus / Short break / Long break does not move
      the dial. The shortened `短い休憩をどうぞ` / `長い休憩をどうぞ` titles fit at
      the normal 34-point title size.
- [ ] The arrows do not wrap: Focus shows only the next arrow, Long break only
      the previous one, Short break both. A hidden arrow keeps its slot, so the
      dial does not move, and it cannot be clicked or reached by VoiceOver.
- [ ] Changing the idle mode slides the dial readout in the order the modes sit
      in, not the arrow's: the previous arrow moves everything right, so the
      earlier duration arrives from the left, and the next arrow mirrors it. The
      outgoing value is cut off at the plaque edge rather than floating over its
      face. The swap runs whenever the mode changes, even when the old and new
      durations read the same, so all-equal and two-equal duration sets work
      through both the arrows and dots. Reduce Motion swaps it without motion.
- [ ] Rapid mode changes leave no stuck or duplicated readout: each swap
      replaces the previous one, and the duration always settles centered.
- [ ] All three mode dots use the mode accent at full opacity; only the active
      dot is wider. A single current-mode label below the dots names the mode.
- [ ] The visible dots stay 6 points apart in all three modes. Each target is
      20 points tall and covers its half of each gap. Clicking either side of
      the midpoint selects the nearer dot. Hovering a dot or arrow shows its destination
      and configured minutes, including after duration or language changes.
      VoiceOver still announces the selected dot and current mode on arrows.
- [ ] The primary uses the active mode fill in every state: Focus brick,
      Short break leaf, Long break deep sage. Start, Pause, and completion share
      the fill; labels pass 4.5:1 and there is no second ink-key or rail style.
- [ ] In all six languages, Focus and both breaks show `Start` while idle,
      `Pause` while running, and `Resume` while paused. VoiceOver describes
      resuming the remaining time. Resume continues the same interval and
      the completion screen still offers `Start`.
- [ ] The timer primary is fixed at 190×49 and centered in the 300-point row
      in idle, running, and paused states. Start, Pause, resume, and pause keep
      its width, edges, and centerline fixed. The completion primary remains
      full-width and is not affected by the timer's fixed width.
- [ ] Running and paused rows show a `forward.end.fill` control with a 48×49
      hit area flush with the trailing edge, a 20-point glyph, and a 7-point
      gap from the primary. Idle keeps 55 points free on both sides.
- [ ] The end control has no resting plate or border, uses muted ink, and draws
      the 36-point plaque/brass disc only on hover or keyboard focus. Hover help
      and VoiceOver use `End focus interval` / `End break` with the existing
      hints. Reduce Motion removes the press scale; Reduce Transparency changes
      the disc fill but not its size.
- [ ] Clicking anywhere in the end control's 48×49 area acts without touching
      the primary. Focus and break running both end immediately with no inline
      confirmation or dialog. Focus advances to the recommended Short or Long
      Break; Break advances to Focus. Each next phase is ready or auto-starts
      according to its setting.
- [ ] Tab reaches End while running or paused. Its focus disc is visible and
      Return/Space activate it. Ending a paused focus counts only time spent
      focusing, advances the round once and never records a natural completion.
      Test both breaks, the last Focus in a cycle and both auto-start settings.
- [ ] In the timer panel, Space and Return activate the primary unless a
      focused control consumes them. Holding a key does not toggle repeatedly.
      Left and Right select adjacent idle modes without wrapping. Settings and
      text editing retain their keys. Esc cancels editing before it can close
      the panel. Cmd+, opens Settings.
- [ ] Check the running focus footer through rounds 1–4 including an early end.
      It predicts a short break for 1–3 and a long break for 4. Each break has
      its own rest prompt. Natural completion shows the original focus duration
      or the appropriate short/long break prompt, even after changing durations.
      Check that 180:00 fits one line before and after starting the offer.
- [ ] The mode selection slides with keyboard and pointer input. Pause and
      Resume crossfade. Natural completion gives the dial one brief glow,
      including auto-start. End and reopening Settings never replay it. Reduce
      Motion skips these transitions.
- [ ] The idle ambient light follows the selected mode dot: Focus upper left,
      Short break overhead, Long break upper right.
- [ ] In Ready, the menu-bar glyph follows the selected mode immediately: Focus
      shows the outline flame, Short break and Long break show the cup. Ready
      never shows remaining minutes or a progress arc.
- [ ] The idle dial has no hand and an empty recessed channel between thin
      brass edges; the readout shows the selected configured duration.
- [ ] Starting a focus or break from every Ready path (manually selected Focus,
      Short break, or Long break, and the next Ready mode after End or `▷|`),
      and Start on the natural-completion screen for both the offered Break and
      the offered Focus, sweeps the mode-colored channel arc from empty to full
      clockwise over 0.3s, then drains it counterclockwise. The timer starts
      immediately; no value clamps at 60 minutes, so 5-, 90-, and 180-minute
      intervals each use the full circle.
- [ ] Switching idle modes leaves the channel empty and moves only the readout,
      mode accents, and ambient light.
- [ ] Starting a focus or break keeps the dial and primary in place; the status
      line appears in the mode row below the dial.
- [ ] The fixed 60-tick ring remains in every state; only the 12, 3, 6 and 9
      o'clock marks are larger, and no tick is hidden under or clipped by the
      arc.
- [ ] Pausing freezes the channel arc at the remaining fraction; resuming drains
      it from the same point.
- [ ] At 0% the channel is empty, all 60 ticks and both thin brass edges remain,
      and the dial still reads as an instrument.
- [ ] The running and paused caption names the mode, the running break title
      reads `Short break` / `Long break`, and the idle/completion caption stays
      `READY`.
- [ ] Short break and Long break dials announce `Short break timer` /
      `Long break timer`; VoiceOver does not announce every second.
- [ ] The completion screen has no hand and an empty channel; its readout shows
      the offered duration, and its primary uses the offered mode fill.
- [ ] Check the 22×22 pt menu-bar template image at 1× and 2×, in both Light
      and Dark menu bars with Reduce Transparency on and off. The center
      glyph takes the system label color and stays static. Rest has a thin
      oval cup rim, a right handle, and a saucer rim that breaks behind the
      cup. Candle has an outer flame and a hollow inner flame that meets it
      at the base. Both outlines stay clear of the progress ring.

      | Mode | Idle and running | Paused | Completed |
      | --- | --- | --- | --- |
      | Focus | Candle | Two vertical bars | Candle |
      | Short break | Rest | Two vertical bars | Candle |
      | Long break | Rest | Two vertical bars | Candle |

      The remaining-time arc drains while running, freezes on pause, resumes
      from the same point, and leaves a faint ring at completion. The minute
      label follows its setting. VoiceOver reads the status item's label and
      timer state.
- [ ] A paused interval shows the paused status line and the paused footer tip.
- [ ] In both themes with Reduce Transparency on and off, the mode name,
      timer status, completion prompt, and footer tips stay readable on one
      line at 4.5:1 contrast or better. Check editing tips and paused text
      in all six languages. Settings descriptions, notification details and
      the version stay legible without truncation or scrolling.
- [ ] Settings uses the plain card background; no ambient rim, glow, or shade
      is visible there.
- [ ] Settings starts with the timer heading and Back on the same row, with no
      separate page title or top rule. Click the gear and click again without
      moving the pointer. Back returns to the timer with the popover still open.
      Repeat from the completion screen and check that the top edge stays put.
- [ ] The timer heading matches the auto-start labels in size, weight and
      spacing. The minutes unit uses the same size with regular weight and
      secondary text color. The other two group headings keep the smaller
      tracked style.
- [ ] Check the three groups in order. TIMER contains durations and both
      Auto-start switches, off by default and preserved across relaunches.
      SOUND & NOTIFICATIONS contains the two sound menus and permission row.
      GENERAL contains menu-bar minutes, the segmented theme picker and language.
- [ ] At 1x the rules between groups and above the footer are visible. Rows
      within each group use spacing. The selected theme is clear in both themes.
- [ ] The timer card is 340×510 (2:3). Settings uses the same 340-point width
      and its measured height; opening Settings changes only the height, and
      closing it returns to 340×510 without moving the popover's center.
- [ ] Switching languages on the timer changes only copy: the dial, mode
      dots, arrows, primary/end controls, header icon and footer keep their
      frames and positions. The primary keeps its 190-point width untruncated
      and, while running, the end control keeps its 48-point trailing slot. The
      title slot stays fixed at full line height.
- [ ] Switching languages in Settings changes only copy and its measured
      height. The 340-point width, section hairlines, toggles, language picker
      and footer controls keep their horizontal insets; no separator is sized
      from its label text.
- [ ] The Settings card grows to fit its content: the three duration fields,
      both Auto-start rows, the notifications explanation, and the footer all
      stay visible with no scrollbar, in all six languages, both themes, and
      with notifications allowed or denied. The card is never shorter than the
      timer page's card plus the settings rows.
- [ ] Changing the mode animates the light over 850 ms; with Reduce Motion
      enabled the pose updates without movement.
- [ ] Reduce Transparency keeps the ambient layers legible and does not
      wash out the mode controls.
- [ ] Mode selection, start, pause, resume, end early, skip, and done actions work.
- [ ] The menu-bar icon, optional minutes, progress, and paused/completed states
      match the timer state.
- [ ] Completing a break returns the menu-bar icon to the resting focus dial.
- [ ] Left-click opens the popover. Right-click or Control-click opens the menu.
      Check all three configured starts, Pause, Resume, End, the next offer and
      Done for now. A menu open across a transition cannot affect the next timer.
      Verify the tooltip after changing durations or language, pausing and
      resuming. Only running intervals show an end time.
- [ ] Settings, About, Check for Updates, and Quit work from their menus.
- [ ] Notification status and saved-state error messages are understandable
      and dismissible.
- [ ] Light, Black, and System appearances are checked.
- [ ] Reduced Transparency is checked and does not make content unreadable.
- [ ] VoiceOver labels and announcements are meaningful for the main timer actions.

### Current task

- [ ] The timer and completion screens keep the 340×510 card and the
      `18 + 6 + 16 + 6` title/task/dial stack; the dial, mode row, controls, and
      footer do not move in any state or language.
- [ ] Focus idle and both break-completion screens allow editing the next task.
      Start snapshots the edited task without changing earlier records. Done
      for now saves a nonempty draft. Focus running, paused and focus completion
      show read-only text. Break idle, running and paused reserve the empty slot.
- [ ] The editable row has a full-width, 28-point-tall pointer target. Editing uses
      a centered native field, brass underline, accent caret, and a cancel
      control (X) with at least a 28×28 target that does not cover the field.
- [ ] Clicking the row edits at the end; Return saves; Esc and X cancel without
      closing the popover and return focus to the task row; clicking elsewhere
      or closing/quit saves a non-empty draft and preserves the stored task for
      an empty one; Return on an empty field is the only clear path. The footer
      distinguishes saving a new title, renaming an existing task, and clearing
      the stored task, with no layout shift.
- [ ] Task options appear only in the editor. Recent tasks are ordered by
      latest focus end time, group by
      task ID, and use the latest recorded title. Selecting one restores its ID
      and discards an uncommitted draft. New task starts with an empty field and
      saves under a new ID, even with the same title. Cancel or empty submission
      in New task preserves the previous task. With no recent tasks and no
      current task, the editor still accepts direct entry.
- [ ] Real-pointer verification: X restores the previously stored task, closes
      the editor, and focuses the row without saving; any other card click
      commits once and exits, including the error banner's live-frame variant;
      an empty click-away leaves the stored task intact; the full row, including
      its left/right margins, stays editing; a long press on X or an
      X-to-outside drag does not commit; controls still fire after the commit.
- [ ] The task stays on one line with a tail ellipsis, exposes the full value in
      the tooltip and accessibility, collapses newlines, and limits input to 60
      grapheme clusters.
- [ ] Keyboard editing shortcuts: with the editor focused, Cmd+A selects the
      whole draft, including a long draft that scrolls or truncates; typing
      replaces the selection; Cmd+A again re-selects the new text; Cmd+C, Cmd+V,
      Cmd+X, Cmd+Z, and Cmd+Shift+Z act on the draft; Shift+arrow extends the
      selection. None of them saves, clears, or cancels the draft, and focus
      stays in the editor. With no editor open, Cmd+A does nothing. Checked in
      Light and Black.
- [ ] The six task keys plus the clear hint are complete in all six languages,
      and the placeholder, editing hint, and clear hint fit without moving the
      dial or controls.
- [ ] Light, Black, Reduced Transparency, VoiceOver labels, and the keyboard
      order (row → editor → cancel) are checked; VoiceOver reports `Cancel
      editing` for X. Light placeholder contrast uses the accepted V1
      `mutedInk` value without changing the shared token.
- [ ] A focus ledger that cannot be read keeps queued session records in
      `state.json` and retries them on the next save; a session already in the
      ledger is never appended twice.

### Localization

- [ ] English, Simplified Chinese, Traditional Chinese, Japanese, Vietnamese,
      and Korean are available in the language picker as System Default plus
      the six autonyms, in that order.
- [ ] The home popover and completion states fit without clipping in all six
      languages.
- [ ] Settings rows stay aligned across all six languages in both themes, with
      no visible scrollbar.
- [ ] Switching language updates the popover, menus, status-item copy, and
      typography immediately without restarting the timer.
- [ ] A pending notification is rescheduled for the existing end date after a
      language change.
- [ ] String Catalogs contain every required key in all six localizations,
      including Vietnamese and Korean `InfoPlist.strings`.
- [ ] Vietnamese titles use Palatino without mixed-font diacritics; Korean
      titles use AppleMyungjo and interface copy uses Apple SD Gothic Neo.
- [ ] The app menu, status-item menu, tooltip, menu-bar minutes, About
      copyright, notifications, and VoiceOver copy are correct in all six
      languages.
- [ ] Settings has no scrollbar with notifications allowed and denied in all six
      languages and both themes.
- [ ] An explicit Vietnamese or Korean selection survives relaunch.
- [ ] With System Default active, macOS per-app language set to Vietnamese or
      Korean applies on the next cold launch.
- [ ] The release record states "team internal cross-review, no external
      native-speaker certification."

### Notifications and sound

- [ ] Settings offers an explicit request before the first notification decision,
      an explanation and system settings after denial, and system settings when
      authorized. The arrow beside On opens notification settings and has a
      descriptive tooltip. Permission changes must not revive a paused notification.
- [ ] Running and paused Settings explain when new durations apply. Turning on
      both auto-start switches explains continuous cycling. Check the back
      tooltip and footer with these messages in all six languages.
- [ ] Replay each selected sound twice without changing the saved voice. None
      and unavailable recordings have no replay action.
- [ ] Both sound menus align with the right edge of the language menu. Each
      circular replay button sits to the left, outside the menu border. Clicking
      it plays the sound without opening the menu. Hiding replay leaves the
      menu in place. Check switch and picker hints with hover and VoiceOver.
      Continuous cycling, unavailable voices and
      denied notifications keep visible explanations.
- [ ] The focus-completion notification reads `Time for a break.` and fits both
      a waiting break and an auto-started break.
- [ ] The break-completion notification reads `Time to focus.`, fits both a
      waiting focus and an auto-started focus, and fires once when the popover
      is closed.
- [ ] An auto-started focus schedules its focus-end notification and updates the
      menu bar to the running focus state.
- [ ] An auto-started break schedules its break-end notification and updates the
      menu bar to the running break state.
- [ ] Starting, pausing, resuming, ending, and switching language keep the
      pending notification consistent with the timer.
- [ ] The notification race matrix passes: Start→Pause, Start→End,
      Start→Pause→Resume, delayed authorization followed by Pause, sleep/wake
      completion, and auto-start each leave only the latest intent pending; no
      stale notification is installed, authorization is requested at most once,
      and auto-start never creates a second ticker.
- [ ] Chime and ticking settings behave as labeled.
- [ ] Completion chime and Tick sound each have a title, hover help and one
      voice menu. Choices include None, Synthetic, Wood, and Clock alarm / Clock
      recording. A fresh install starts with chime Synthetic and tick None; an
      old state file with chimeEnabled true / tickEnabled false maps to
      Synthetic / None.
- [ ] Picking a voice other than None previews it once; picking None is silent
      and stops any preview; a new selection replaces the previous preview;
      closing Settings, sleep, or a real completion chime stops the preview.
- [ ] The menu is the on/off control: chime and tick playback follow the
      selected voice, and the persisted enabled flags are written from it.
- [ ] Clock recording plays the bundled tick/tock and Clock alarm plays the
      bundled focus/break excerpts; when Resources/Sounds/PixabayClock or
      Resources/Sounds/PixabayChime is missing, only that option is disabled
      and labeled "Unavailable in this build", a stored selection is kept, and
      playback falls back to Synthetic.
- [ ] The Settings card measures about 735 points with both voice rows, stays
      under the 760 cap, and clamps to the screen's visible height minus 16
      points on smaller displays while keeping its rows at full height.
- [ ] Focus completion plays the rising chime; break completion plays the lower
      descending mirror; the single Completion chime switch mutes both.
- [ ] With a chime selected, auto-start waits min(chime length + 0.15 s, 2.0 s):
      about 1.13 s after a synthesized focus chime, 1.09 s after a synthesized
      break chime, and 2.0 s for the long recorded alarm. A long chime keeps
      playing into the next interval instead of being cut at the switch.
- [ ] With the chime set to None, auto-start has no 2.0 s delay.
- [ ] An auto-started focus plays its first tick on the 25:00 -> 24:59
      transition, with no extra tick at 25:00; manual start and pause/resume do
      the same.
- [ ] Sleep/wake does not cause duplicate completion notifications or sounds.

### Updates

- [ ] Notify, Download, and Never modes behave as documented.
- [ ] Check Now and Check for Updates work and report availability correctly.
- [ ] The circular arrow beside the version opens update controls. Its red
      dot appears only when an update is available or ready to install.
- [ ] With the update panel open, clicking anywhere on the Settings card
      outside the panel—including the 20-point side bands and the top and
      bottom outer edges—dismisses only the panel; that click does not
      activate the control underneath, and a second click works normally.
- [ ] Opening the update panel while a duration is being edited ends that
      edit, and dismissing the panel leaves no Settings field receiving later
      keystrokes.
- [ ] The circular arrow and Later close the panel, Check Now and Install run their
      existing actions, blank space inside the panel keeps it open, and the
      update-mode and Beta controls change only their own state without
      dismissing the panel.
- [ ] Update UI is readable in all supported languages and both themes.
- [ ] The Beta updates switch is hidden in debug builds and present in release
      builds.
- [ ] Switching Beta updates on reads the `beta` feed, finds a newer beta
      build, and leaves a running timer untouched.
- [ ] Switching Beta updates off returns to the stable feed without
      downgrading the installed beta.

### Documentation

- [ ] If the home popover UI changed, `README.md` copy and screenshots are updated.
- [ ] `../../DEVELOP.md` reflects any changed build, signing, localization, or release steps.

## Motion baseline (60 fps)

This gate covers the timer-readout transition. Run it for any change to mode
switching, the readout animation, timer-card layout, popover sizing, or the
arrow and dot controls. A motion change is not complete while this gate is
`SKIP`; record the reason and do not ship it on the strength of a final-state
check alone.

### Tooling

- `scripts/record-motion-baseline.sh [app-bundle] [output-dir]` records four
  60 fps clips — 5/5/5 and 5/5/15, Light and Black — extracts per-frame
  readout metrics, and writes one `.verdict.txt` per clip plus `summary.tsv`.
- The recording terminal needs Screen Recording permission. The script also
  needs `swiftc`, `ffmpeg`, `ffprobe`, `screencapture`, `osascript`, `pgrep`,
  `pkill`, `shasum`, and `rg`.
- The script quits Pomodoro first, backs up the real `state.json`, and restores
  it on exit. Do not run it with an active timer you care about.
- It refuses an output directory that already contains `.mov` files, and it
  uses `/tmp/pomodoro-motion.lock` to prevent two runs at once.
- Per clip it writes `.mov`, `.frames.tsv`, `.ffprobe.txt`,
  `.after-dial.txt`, and `.verdict.txt`.

### Procedure

1. Build the candidate and note the commit SHA. Pass the app bundle explicitly
   so a stale build cannot be recorded:
   `./scripts/record-motion-baseline.sh build/Pomodoro.app <output-dir>`.
2. Keep the output directory with the task evidence; it contains the clips and
   the machine verdicts.
3. Require `PASS` on all four rows of `summary.tsv`.
4. Watch the four clips once at full speed and once frame by frame. The old
   readout must leave to the left and the new readout enter from the right,
   with exactly one transition per switch, no cross-fade ghost, no vertical
   jump, and no width pop.
5. Fill the interpretation record below and keep it with the evidence.

### Frame checklist

`MotionAnalysis` fails a clip outside these bounds; they are regression guards,
not targets:

- Transition duration 280–450 ms.
- One contiguous transition cluster of 17–26 frames (baseline 20).
- 1–4 blank frames at the hand-over.
- End center delta ≤ 0.75.
- Max width ratio ≤ 1.35.
- Direction reported as `old-left/new-right`.
- No vertical movement across the transition (`y_min_variation` and
  `y_max_variation` both 0).
- Frames recorded at ~59.94 fps (`ffprobe` `r_frame_rate` 60000/1001).

### Interpretation record

Baseline recorded 2026-11-26 on `4222dce` (the code is unchanged in `442cb93`,
which only bumps the version). Evidence:
`.workspace/tasks/2026-11-26-motion-qa-baseline/baseline-run-2/`.

| Clip | Frames | FPS | Duration | Blank | Y min/max | End delta | Width ratio | Direction | Verdict |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `555-light` | 239 | 59.94 | 333.7 ms | 1 | 0 / 0 | 0.084 | 1.000 | `old-left/new-right` | PASS |
| `555-dark` | 239 | 59.94 | 333.7 ms | 1 | 0 / 0 | 0.038 | 1.000 | `old-left/new-right` | PASS |
| `5515-light` | 239 | 59.94 | 333.7 ms | 1 | 0 / 0 | 0.079 | 1.013 | `old-left/new-right` | PASS |
| `5515-dark` | 239 | 59.94 | 333.7 ms | 1 | 0 / 0 | 0.129 | 1.000 | `old-left/new-right` | PASS |

Copy this table for each candidate and add the commit SHA, date, verifier, and
the evidence path. A candidate that reuses the baseline values without new
clips is not a verified run.

- [ ] All four clips recorded on the candidate commit at 60 fps.
- [ ] `summary.tsv` shows four `PASS` rows.
- [ ] Frame-by-frame review found one transition, correct direction, and no
  geometry drift.
- [ ] Interpretation record filled in and stored with the clips.

## Fail-closed release gate

- [ ] The release tag is annotated, matches `v` plus
      `CFBundleShortVersionString`, and its peeled commit is reachable from
      `origin/main`.
- [ ] `preflight` accepts the tag and records the version, build, channel, tag
      object, peeled commit, and `main` snapshot.
- [ ] A stable build fails when some but not all of `MACOS_CERTIFICATE`,
      `MACOS_CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID`, and
      `APPLE_APP_PASSWORD` are present, naming the missing secret(s).
- [ ] A stable build is Developer ID signed with stapled notarization, or, only
      when all five of those secrets are absent under the owner-approved
      2026-12-06 exception, ad-hoc and labeled `Signing: ad-hoc` in its notes and
      summary without claiming notarization.
- [ ] The build job is read-only, uploads one recorded artifact, and its summary
      shows the exact DMG SHA-256.
- [ ] `RELEASE_APPROVED_DIGEST` equals that DMG SHA-256 before the protected
      `release` environment is approved.
- [ ] `publish` downloads the recorded artifact, verifies every digest,
      signature, staple, ZIP/DMG, app, and appcast, and never rebuilds.
- [ ] Before any release mutation, `publish` rechecks that the live tag object,
      its peeled commit, and its main ancestry still match `build-info.txt`.
- [ ] The `build` job keeps secrets at step scope; `swift test` and the app
      build cannot read signing or notary credentials.
- [ ] An ad-hoc build is allowed only when all five Developer ID/notary secrets
      are absent. That covers beta builds always, and a stable build only under
      the owner-approved 2026-12-06 exception; its notes and summary say
      `Signing: ad-hoc`.
- [ ] A missing/mismatched stable digest, partial beta signing configuration, or
      any verification failure stops before release mutation.

## After publishing

- [ ] The annotated tag matches `v` plus `CFBundleShortVersionString`, and its
      peeled commit is reachable from `origin/main`.
- [ ] The Release `publish` job publishes `Pomodoro.dmg`, `Pomodoro.dmg.sha256`,
      `Pomodoro-VERSION.zip`, its `.sha256`, `appcast.xml`, and `build-info.txt`.
- [ ] `build-info.txt` persists the tag object, peeled commit, main snapshot,
      signing kind, and the DMG/ZIP/appcast digests the release shipped.
- [ ] A `-beta.N` tag publishes a pre-release and refreshes the rolling `beta`
      release without changing what `releases/latest` serves.
- [ ] A stable release updates the `beta` release appcast so beta testers can
      move to the final build.
- [ ] The Sparkle feed and update archive are publicly readable.
- [ ] The appcast contains valid EdDSA signatures for the feed and enclosure.
- [ ] `./scripts/verify-release.sh --manifest <tag>.json` reports PASS, or every
      failing row is explained in the manifest or release ledger.
- [ ] The stable app and disk image are Developer ID signed, notarized, and
      stapled, or, under the owner-approved 2026-12-06 ad-hoc exception, labeled
      ad-hoc and not described as notarized.
- [ ] The GitHub release summary and release notes are correct.
- [ ] A clean download can be installed and launched.

## Sign-off

- [ ] Every applicable item is checked, or the exception and reason are recorded.
- [ ] The release is approved for publishing.
