# Reviewing planned weights

[Project and acceptance criteria](https://linear.app/lobstertail/project/adaptive-progression-after-breaks-and-missed-targets-a69c1d964478/overview)

The week planners write each plan first. `PlanReview` can then lower a weight for two reasons. It never raises one, and it keeps the planned sets and reps.

| What happened | What the lifter gets |
| --- | --- |
| 3 weeks or more since the lift's last working set | The plan as written. If set 1 falls 2 or more reps short, sets 2 and up get lighter to match it. |
| A day below 90% of its planned weight × reps, two weeks in a row | No more than last week's weight for that lift on that day. A hypertrophy lift can step down once. |

## Breaks

- Start marks each lift that was away (`backFromBreakValue`). After 3 weeks without any workout it asks first, and No turns off Adjust After Breaks until it's turned back on in Settings.
- Logging set 1 decides the rest (`easeLaterSets`). A later set's weight is multiplied by (30 + reps done) / (30 + target), Epley's formula, then rounded to a load the lifter has. 5 of 8 reps at 185 lb makes the next sets 170 lb.
- Reopening set 1 or fixing its reps works the later sets out again. A weight the lifter typed on a later set stays, and so do logged sets.
- Only the weight to lift changes, never the planned weight, so the day still counts against its original target.
- Reps left can't be used, because the lifter gives it after the last set.
- Only completed working sets of the lift itself, or an import of it, reset its clock. A one-time substitute counts for the lift that was done.
- A lift away so long that the plan has no weight starts from its max before the break.
- Bodyweight, added weight, bands, holds, cardio, exercises changed by hand and exercises waiting on a pain check-in are left alone.

## Missed targets

- The target is the planned weight × reps when the workout started. Removing a set doesn't lower it, and an added set counts toward it.
- Days match by their place in the week, so missing on Day 2 never limits Day 1.
- A skipped day, a substitute or a deload breaks the streak.
- This runs whatever the break setting says, and already shows in the week's preview.

## The Watch

The Watch holds only the running program, so the iPhone sends it a `BreakHistory`: for each lift, when it was last trained and its max. The Watch keeps it for a start away from the iPhone. The start carries the lifter's answer and time, and the iPhone applies the same rule to the sets as they arrive.

## Why these numbers

The 3 weeks follow [Bosquet et al. (2013)](https://pubmed.ncbi.nlm.nih.gov/23347054/), a meta-analysis of 103 studies: strength loss only became significant between the third and fourth week without training. How much a lifter loses varies, so set 1 measures it instead of a set percentage. No study tests this exact rule.

The 2 reps is a choice. One rep short is common on any day. The 90% comes from the project.

Earlier versions forecast the loss, first from related lifts and then from the weeks away. Replayed over 243 returns in one long training log, both missed the lifter's actual strength by about 21%. In 230 of those returns with enough sets, using the first set brought the error on the later sets from 22.8% to 14.7%. It's one lifter's log, and they chose those weights themselves.
