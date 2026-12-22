# Repository Instructions

- Explain only by default. Do not write, edit, create, delete, move, or patch any file unless the user gives explicit permission and explicitly instructs you to make that file change.
- When the user asks how code should be reworked, provide explanation and illustrative code only. Do not interpret discussion, examples, requests for guidance, or phrases like “let’s rework this” as permission to modify files.
- Before making any file change, verify that the current user message explicitly authorizes implementation or editing. If it does not, do not change files.

## Timestamps in UTC

Any timestamp written outside the lifter's own screen is UTC with a `Z` suffix: commit dates, logs, traces, exported debug files, generated files, docs, test fixtures and CI output. Commit with `TZ=UTC` set (for example `TZ=UTC git commit …`), since git otherwise records the machine's time zone. Dates the app shows lifters stay in their local time.

## Required simulator check: bottom bar and number pad

Every agent MUST run this check on the iOS Simulator before handing off any change that touches UI, layout, navigation, or text input. Do it in both light and dark mode, with the software keyboard showing (Simulator > I/O > Keyboard > uncheck "Connect Hardware Keyboard").

1. **At rest, nothing sits under the bottom bar.** On Program detail (Resume / Start), New Program (Start Program), New Template (Save) and a workout's exercise screen (the exercise strip), nothing sits under, touches or covers the gear and the Programs / Templates switcher once scrolling stops. Scrolled content may pass under the glass, like Safari.
2. **The number pad covers the bottom of the screen.** On a workout's exercise screen, tap a Weight or Reps field. The number pad slides over the bottom of the screen. The exercise strip, the gear and the switcher stay where they were and do not move up above the number pad.

Also run `PowerJackTests/KeyboardLayoutTests`. It guards the layout pieces behind these rules (`powerJackTabPage` and `keyboardSlidesOver()`), but only the simulator shows the real screens, so the check above is still required. Say in your hand-off that you ran both and what you saw.

## CI test sets

The "Unit tests" check has two sizes. Pull requests into main and pushes to main run the quick set: every suite except those listed in `scripts/ci/release-only-tests.txt`. Release pull requests (release/<version> or main -> staging, staging -> prod) and manual runs with "full" on run everything. The quick set keeps data safety (upgrades, store recovery, deletion, merging, sync, import, export, the CloudKit schema), the training engines' rules and `KeyboardLayoutTests`. The list holds the long simulations, screen-by-screen UI tests and chart and search checks.

New suites run in the quick set by default. Add a suite to the list only when it's slow and not about keeping lifters' data safe. When you change code a listed suite covers, run that suite yourself before handing off, since main won't.

## Keep the FAQ in step with the app

Every in-app FAQ entry (`Features/Settings/Models/FAQ.swift`) is tied to the code it explains in `docs/faq/faq-code-map.json`. This is developer book-keeping only: nothing about code ever appears in the FAQ itself.

- Before handing off any change, run `python3 scripts/faq/faq_check.py`. It lists entries whose code changed (STALE), entries with no code linked (UNMAPPED), and links that no longer resolve (BROKEN). The "FAQ check" pull request check runs it too.
- For each STALE entry, re-read the answer against the new behavior, fix the answer (and its screenshot if the screen changed), then run `python3 scripts/faq/faq_check.py --stamp "<question>"`.
- A new button, menu item, setting or feature gets its own FAQ entry in the matching lower topic, written in plain words with a circled light and dark screenshot (`Assets.xcassets/FAQ/<name>.imageset`), and a code link in the map. A link can narrow a big file to the lines matching a pattern (`"lines"`), so unrelated edits there don't flag the entry.
