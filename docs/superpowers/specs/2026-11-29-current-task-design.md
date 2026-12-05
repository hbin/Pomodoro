# Current Task

**Product specification**

| Field | Value |
| --- | --- |
| Status | Draft for approval |
| Date | 2026-11-29 |
| Platform | macOS 15+ |
| Parent design | `2026-11-21-pomodoro-product-design.md` |

> **Amends 2026-11-29:** This promotes the first increment of the product
> design's future “Project and task tracking” consideration: an optional task
> attached to the current interval. It does not add projects, a task queue,
> estimates, completion tracking, scores, or a dashboard.
>
> **Product-spec change:** The parent design says the app stores no task or
> session-history data. This design deliberately changes that: V1 stores one
> optional current task and a local, append-only focus ledger used only for
> future statistics. Nothing leaves the machine.

## 1. Summary

Current Task adds one optional line of context to the timer: the thing the user
is focusing on. It is not a task manager. There is one current task, no task
list, no project, no estimate, and no completion workflow.

The task is optional. With no task, the timer works exactly as it does today:
open the popover, press Start. The task is never required to start an interval.

The current task persists across focus intervals, breaks, and relaunches. It
changes only when the user edits or clears it. Starting another Focus never
prompts for the task again.

V1 also writes an invisible, local focus ledger. Each Focus interval records
its task identity, actual focused time, and whether it completed naturally.
There is no statistics UI in V1; the ledger exists so a later statistics
feature can answer “how much time and how many pomodoros did each task get?”
without a data migration or a history gap.

## 2. Goals

1. Let a user attach one optional task to a Focus without adopting a
   productivity system.
2. Preserve the two-interaction start: open the popover, press Start.
3. Keep the current task visible but subordinate to the timer.
4. Persist the current task across Focus, break, quit, and relaunch.
5. Record every Focus session locally for future per-task statistics.
6. Keep task attribution unambiguous: one Focus interval belongs to one task.
7. Preserve existing timer, notification, menu-bar, theme, localization,
   persistence, and accessibility behavior.
8. Keep all statistics UI out of V1.

## 3. Non-goals

- A task list, inbox, queue, projects, tags, priorities, due dates, or notes.
- Estimates, recurring tasks, subtasks, dependencies, or completion tracking.
- A statistics screen, charts, streaks, scores, productivity ratings, or a
  dashboard in V1.
- Break statistics. V1 records Focus sessions only.
- Task names in notifications or the menu bar.
- Cloud sync, accounts, network requests, or telemetry.
- Editing the task while a Focus is running or paused.
- A “save focus history” setting. V1 records locally by default; a later
  statistics surface owns “clear history.”
- Any change to P4 or the parked accessibility work.

## 4. Product Rules

### 4.1 One current task

- The app stores at most one current task.
- A task is `TaskIdentity { id: UUID, title: String }`.
- The task is optional; `nil` is valid and is the default.
- The task persists across Focus intervals, breaks, and relaunches.
- The task changes only through an explicit edit or clear.

### 4.2 Task identity

- Creating a task from empty generates a new `id`.
- Editing the title keeps the same `id`; this is a rename.
- Clearing the task sets it to `nil`; the old `id` remains in historical
  sessions.
- Clearing and then entering the same title again creates a new `id`. A future
  recent-task picker may offer reuse; V1 does not.
- The current task title is trimmed; empty or whitespace-only input is `nil`.
- Internal whitespace and newlines collapse to single spaces.
- The maximum stored title length is 60 characters.

### 4.3 When the task can be edited

- Editable: idle only.
- Read-only: running, paused, focus-completion, break-running, and
  break-completion screens.
- To change the task during a Focus, end the Focus and return to idle.

This rule keeps one Focus interval attributable to one task. Allowing a task
change mid-Focus would require splitting one interval into multiple timed
segments, which V1 deliberately avoids.

### 4.4 Breaks and completion

- A running break hides the task; the task slot is blank but reserved.
- A focus-completion screen shows the task above the break offer.
- A break-completion screen shows the task above the next-focus offer.
- The task remains after completion, `Done for now`, and early end.

### 4.5 Placeholder is not a task

The idle empty state shows `＋ What are you working on?`. This is a localized
placeholder, not a default task name. It is never stored, never appears in the
ledger, and never becomes a task called “What are you working on?”.

With no task, Focus sessions are recorded with `taskId = nil` and
`taskTitleSnapshot = nil`.

## 5. UI And Interaction

### 5.1 State table

| State | Title | Task row | Editable |
| --- | --- | --- | --- |
| Idle, no task | `Ready to focus` | `＋ What are you working on?` | Yes |
| Idle, task set | `Ready to focus` | Task text + pencil | Yes |
| Editing | `Ready to focus` | Inline field + brass underline + cancel | Yes |
| Focus running | `Focus` | Task text, read-only; blank if no task | No |
| Paused | `Paused` | Task text, read-only; blank if no task | No |
| Focus completion | `Short break` / `Long break` | Task text, read-only | No |
| Break running | `Short break` / `Long break` | Blank; task hidden | No |
| Break completion | `Focus` | Task text, read-only | No |
| Relaunch | Restored state | Restored task | Per state |

### 5.2 Editing

- Clicking the idle task row opens the editor in place.
- The editor is a plain text field, centered, with a 1-point brass underline.
  There is no box, border, or card.
- Clicking the row places the cursor at the end of the existing text.
- Standard macOS editing shortcuts work while the editor is focused. Cmd+A
  selects the whole draft, including a long draft that the field scrolls or
  truncates; typing then replaces the selection, and Cmd+A again re-selects the
  new text. Cmd+C, Cmd+V, Cmd+X, Cmd+Z, Cmd+Shift+Z, and Shift+arrow selection
  behave as in any native text field. None of them saves, clears, or cancels the
  draft, and focus stays in the editor.
- Return saves a non-empty draft.
- Return with an empty field commits `nil` and clears the stored task.
- Esc cancels and restores the previous value, returning focus to the task row.
- The X button also cancels; it is a cancel affordance, not a clear control.
  It returns focus to the task row and never commits the draft.
- Clicking elsewhere inside the popover and closing the popover commit a
  non-empty draft; an empty draft is not committed and preserves the stored
  task.
- While editing, the footer replaces its usual tip with a localized hint that
  follows the draft: “Return to save · Esc to cancel” when the draft is
  non-empty, and “Return to clear task · Esc to cancel” when the draft is empty.
- Drafts are not persisted; only a committed task is saved.
- The pencil is visible only in idle. Running, paused, completion, and break
  screens do not show it.

### 5.3 Long text

- The task is always one line.
- Display truncates with a tail ellipsis at the available width.
- The full value is available through the tooltip and VoiceOver.
- The task never wraps and never changes the card height.

## 6. Layout And Visual

### 6.1 Geometry

The card remains exactly 340 × 510 points and the dial remains 203 points.
The title and task keep their existing geometry while the lower deck moves
down 8 points (the approved D8 layout):

- Card: 340 × 510.
- Dial: 203 points.
- Title frame: 65–113; title top padding 18.
- Task frame: 119–135; task slot 16 points high, 6 points above.
- Task hit target: 28 points, spanning 113–141.
- Task-to-dial frame gap: 14 points (was 6).
- Dial top: 149 (was 141).
- Mode/status row top: 360 (was 352); row height 28.
- Primary control top: 408 (was 400); row height 49.
- Footer: unchanged at about y 478–492.

The 8-point shift applies to the whole lower deck, so idle, running, paused,
break, and completion keep the same relative composition. The fixed footer and
the 28-point task hit target are preserved; the task hit target is 8 points
clear of the dial.

The completion screen uses the same dial top padding, so its dial sits at the
same lower-deck offset as the timer and its bottom-anchored body and controls
do not jump.

### 6.2 Task typography

- Font: `Typo.sans(12.5)`, line height 16.
- Task text: `palette.ink` when set.
- Placeholder and pencil: `palette.mutedInk`.
- Pencil: 11-point SF Symbol, decorative.
- Edit underline: 1-point `palette.brass`.
- Cursor: `palette.accent`.
- Cancel control: a 13-point circle with `palette.plaque` fill and a
  `palette.mutedInk` xmark glyph, inside a 28 × 28 hit target.
- The cancel control’s accessibility label is `Cancel editing`; X and Esc
  cancel editing rather than clearing the task.

No new colors or fonts are introduced. The task uses the existing `Palette`
and `Typo`.

### 6.3 Layout stability

- The task slot is reserved in every state. With no task in running, paused,
  or break states, the slot is empty rather than removed.
- The dial does not move between idle, running, paused, completion, or break.
- The task never changes the card size.
- Six languages must not shift the dial, mode row, controls, or footer.

## 7. Data And Persistence

### 7.1 Persisted state additions

`PersistedState` gains:

```text
currentTask: TaskIdentity?
activeFocusSession: ActiveFocusSession?
```

Both default to `nil`; old state files without the fields decode as `nil`.

```text
TaskIdentity {
  id: UUID
  title: String
}

ActiveFocusSession {
  sessionId: UUID
  taskId: UUID?
  taskTitleSnapshot: String?
  startedAt: Date
  plannedSeconds: Int
}
```

`activeFocusSession` is persisted so a session that completes while the app is
closed can still be recorded on the next launch.

### 7.2 Focus ledger

Every Focus interval appends one `FocusSessionRecord` to a local,
append-only `focus-sessions.jsonl` under the existing Application Support
container:

```text
FocusSessionRecord {
  schemaVersion: Int        // 1
  sessionId: UUID
  phase: String             // "focus" in V1
  taskId: UUID?
  taskTitleSnapshot: String?
  startedAt: Date
  endedAt: Date
  focusedSeconds: Int
  plannedSeconds: Int
  completion: String        // "natural" | "endedEarly"
  focusCyclePosition: Int
}
```

Rules:

- One line per Focus interval.
- JSONL is append-only; the app does not rewrite the whole history on every
  timer action.
- `focusedSeconds` excludes paused time.
- Natural completion records `endedAt` as the scheduled end date and
  `focusedSeconds = plannedSeconds`.
- Early end records `endedAt` as the end time and the actual focused seconds.
- Breaks are not recorded.
- A Focus with no task records `taskId = nil` and
  `taskTitleSnapshot = nil`.
- A Focus uses the task snapshot captured when that Focus started. A later
  rename does not rewrite old records.
- Readers deduplicate by `sessionId`.
- Malformed lines are skipped when reading and do not affect the timer.
- A ledger append failure must never block or alter the timer. The active
  session remains retryable in `PersistedState`; readers still deduplicate by
  `sessionId`.

### 7.3 Session lifecycle

1. Start Focus: create `sessionId` and `ActiveFocusSession`; persist.
2. Pause/resume: same session; focused time stops and resumes.
3. Natural completion: append a `natural` record; clear the active session.
4. End early: append an `endedEarly` record; clear the active session.
5. Auto-start Focus: each Focus gets a new session.
6. Quit/relaunch while running or paused: restore the active session.
7. Relaunch after a Focus completed while the app was closed: reconcile, append
   the record once, then clear the active session.

## 8. Future Statistics Contract

This section defines the semantics V1 must preserve; the statistics UI is a
later surface.

- Overall totals include every Focus session, including sessions with no task.
- Total time = `sum(focusedSeconds)`.
- Pomodoro count = number of sessions with `completion == "natural"`.
- Early-ended Focus sessions count toward time but not toward a completed
  Pomodoro. This matches the existing rhythm distinction.
- Per-task statistics group by `taskId`, not by title.
- A renamed task remains one group; display the latest title snapshot.
- Sessions with `taskId = nil` appear in per-task statistics as a
  `No task` / `未分类` bucket by default. They are never silently dropped from
  overall totals.
- Clearing and re-entering the same title creates a new task group. A future
  recent-task picker may offer reuse.
- Statistics attribute sessions to the local date of `endedAt`; later UI may
  refine day/week/month grouping.

Example: a user completes four Focus intervals with no task in one day. The
day shows four pomodoros and the actual focused minutes in the overall totals;
the task breakdown shows one `No task` row with four pomodoros and those
minutes. It does not show zero.

## 9. Accessibility And Localization

- The idle task row is a button with a label that identifies the current task
  or the add action, plus an edit hint.
- The text field has a localized accessibility label and exposes its full
  value.
- Running, paused, and completion task lines are static text with the same
  accessible name and value.
- The pencil and cancel glyphs are decorative; the surrounding control carries
  the accessible name.
- VoiceOver reads the full task even when the visual line truncates.
- Keyboard: Tab reaches the task row; Return or Space opens the editor; Return
  saves (or clears an empty draft); Esc cancels; the X button also cancels.
- Reduced transparency and both themes use the existing palette.
- New copy uses semantic keys and all six locales (`en`, `zh-Hans`, `zh-Hant`,
  `ja`, `vi`, `ko`):
  - placeholder
  - add-task accessibility label
  - edit-task accessibility label
  - current-task accessibility label
  - cancel-editing accessibility label
  - edit footer hint (`timer.task.hint.editing`)
  - clear-task footer hint (`timer.task.hint.clear`)
- The placeholder is never persisted or used as a task title.

## 10. Implementation Scope

This is a small unit, single-lane (`PARALLEL: 1`), not a chore. It touches
shared state and persistence.

Expected files:

- `Sources/PomodoroCore/Persistence/PersistedState.swift`
- `Sources/PomodoroCore/Persistence/FocusSessionStore.swift` (new)
- `Sources/Pomodoro/Features/Timer/TimerModel.swift`
- `Sources/Pomodoro/Features/Timer/Views/TimerPopoverView.swift`
- `Sources/Pomodoro/Features/Timer/Views/CompletionPopoverView.swift`
- `Sources/Pomodoro/Features/Timer/Views/CurrentTaskLine.swift` (optional new
  view if it keeps `TimerPopoverView` focused)
- `Resources/Localization/Localizable.xcstrings`
- `Tests/PomodoroCoreTests` (persistence and ledger tests)
- `docs/development/testing.md`

No changes to:

- `TimerEngine`, `TimerState`, or timer semantics.
- `StateStore` API or state-file recovery behavior.
- Notifications, menu bar, Settings, README hero copy, or release metadata.
- P4 files or the parked accessibility branch.

Sequencing:

- Branch from current `main`, not from P4.
- P4 stays parked and is rebased later.
- `TimerPopoverView.swift` is touched by both changes; do not run both units
  simultaneously.

Tests:

- Old state without `currentTask` or `activeFocusSession` decodes as `nil`.
- Task create/rename/clear identity rules.
- Natural completion records one `natural` session with the planned duration.
- Early end records one `endedEarly` session with actual elapsed focus time.
- Pause/resume excludes paused time from `focusedSeconds`.
- No-task sessions record `nil` task fields.
- Relaunch reconciliation records a completed background session once.
- Duplicate `sessionId` records are deduplicated on read.
- Malformed JSONL lines are skipped.
- `swift test` and `./scripts/build-app.sh debug` pass on the exact HEAD.

## 11. Acceptance Criteria

- [ ] A user can start a Focus with no task in two interactions; no prompt
      appears.
- [ ] The current task persists across Focus, break, quit, and relaunch.
- [ ] Starting another Focus does not ask for the task again.
- [ ] The task is editable only in idle; running, paused, completion, and break
      screens are read-only.
- [ ] The task row shows the correct placeholder, task, editing, and read-only
      states.
- [ ] The card remains 340×510; the lower deck (dial, mode row, primary
      control, and End control) moves down 8 points; the title, task row, and
      footer keep their positions.
- [ ] No task/with task, long text, and all six languages produce no layout
      jump or overflow.
- [ ] Light, Black, reduced transparency, VoiceOver, and keyboard checks pass.
- [ ] Natural completion, early end, pause/resume, no-task, and relaunch
      sessions produce the specified ledger records.
- [ ] Overall statistics semantics include no-task sessions; per-task
      statistics show a `No task` bucket rather than dropping them.
- [ ] `swift test` and `./scripts/build-app.sh debug` pass.
- [ ] No task list, projects, estimates, statistics UI, task names in
      notifications, task names in the menu bar, or cloud/network behavior is
      added.

## 12. Risks

- Session boundaries are the highest-risk area: pause/resume, quit/relaunch,
  and completion while the app is closed must record exactly once.
- A text field inside an `NSPopover` needs empirical checks for focus, Return,
  Esc, click-outside, and popover-close behavior.
- The 8-point lower-deck shift is small but visible; verify it with the
  longest localized titles.
- The ledger contains task titles and grows over time. It stays local, uses
  the existing sandbox, and a future statistics surface must offer clear
  history.
- The parked P4 branch also touches `TimerPopoverView.swift`; keep the units
  sequential and rebase P4 after this lands.
