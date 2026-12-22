# Adaptive progression

[Project and acceptance criteria](https://linear.app/lobstertail/project/adaptive-progression-after-breaks-and-missed-targets-a69c1d964478/overview) · [V1 forecast and calibration](adaptive-forecast.md) · [Two-year simulations](adaptive-soak.md)

## When PowerJack reviews a plan

Both week planners produce their usual prescriptions first. A two-week miss streak can already affect the upcoming week in previews. Start lets the strength planner refresh from the latest max and then runs one review per eligible row. Because the last set can be weeks older than the planned workout, Start is also where breaks are assessed. Resuming an active workout leaves the plan and its forecast alone.

| Event | Effect |
| --- | --- |
| Fewer than 14 elapsed days since direct work | No break review. A single difficult session can still change the ordinary plan. |
| At least 14 days since the lift, with more recent work on another exercise | Review that lift silently. |
| At least 14 days without a workout and an eligible returning lift | Ask once when starting. Yes applies the return estimates. No turns off break adjustments until re-enabled in Settings → Personalization. |
| Two consecutive weekly shortfalls | Review this exercise on this program day. The break preference has no effect on this review. |
| Both triggers | Calculate from the return forecast once and enforce the local ceiling. |
| No loaded history, pending pain check-in, cardio, timed hold, bands, bodyweight or added weight without known body mass | Keep the usual plan. |

Use elapsed seconds for the 14-day boundary. Only completed working sets of the actual exercise count toward its clock. One-time substitutes count for the lift performed. A logged run or unweighted exercise can prevent the full-break question without resetting a different lift's clock. Imported training days have day precision. Use their calendar date and mapped exercise key. A manual max stays in force under the existing strength-session rule. The 84-day lookback for establishing a starting max is independent of the clock. Where it leaves a previously trained lift blank, the review can use the last observed session estimate.

## Scheduled days and targets

The denominator is the original sum of planned weight in tenths of pounds times reps, frozen when logging starts. Confirming a max before logging finalizes that target. Removing a set leaves the target intact. Added completed working sets count toward the numerator. An attempt passes if completed volume times ten is at least planned volume times nine. Reps in reserve affect the strength estimate. They do not change the volume calculation.

Match the previous two weeks of this program by home order and exercise. Sum repeated occurrences for the day's test and pair each prescription with the same occurrence in the previous day. A skip, substitution, missing or zero target, or scheduled deload interrupts the streak. Partial work followed by skipping the remaining sets counts as an attempt when the workout was completed. Legacy rows without a frozen target can only use the surviving planned sets.

Keep the planner's set count, focus progression and rep targets. Use the normal strength shares of 85% for fives, 90% for triples and 70% for deload fives. Hypertrophy uses the existing starting-weight conversion at each set's prescribed reps. A blank rep target uses the low end of the exercise's rep range. To avoid a sudden reset to a starting load, a hypertrophy review steps down by at most one increment unless the estimated decline is larger. A load increase requires positive evidence and is limited by the forecast. A miss cannot raise the normal plan or exceed the previous prescription, including after rounding. Moderate pain and deloads block increases. When every available load is above the cap, the regular plan stays in place.

## Data and devices

The strength max remains in `powerJackLoadTargetValue` behind `liftMaxPounds`. History still reads old top-set labels and ratings. The older Watch message format can deliver a rating without recalculating any back-offs. The additional optional WorkoutExercise fields hold the frozen volume, original loads and the forecast made before logging. Existing stores read these as nil. Deploy the additive CloudKit fields through the repository's normal schema process before distributing an update.

The phone supplies summarized external history, exercise structures and equipment grids to the Watch as part of the program snapshot. The Watch can use that history with its current program offline. A Watch Start carries the decision and the original date through the existing queue. A Start from an older Watch without a decision leaves the break preference and ordinary loads alone. The phone referee deduplicates actions. Learning replays ordered sessions and scores each return once, so receiving another copy does not increment an independent counter. Settings sync carries the break preference.
