# Two years of adaptive progression

[AdaptiveProgressionSoakTests](../PowerJack/PowerJackTests/AdaptiveProgressionSoakTests.swift) exercises [POW-6](https://linear.app/lobstertail/issue/POW-6), [POW-22](https://linear.app/lobstertail/issue/POW-22) and [POW-23](https://linear.app/lobstertail/issue/POW-23). The histories are synthetic. Use [the separate forecast evaluation](adaptive-forecast.md) to assess prediction error.

## Reproduce a trial

Run the PowerJack scheme on an iPhone simulator with `-only-testing:PowerJackTests/AdaptiveProgressionSoakTests`. Each test argument is a seed from `100 × agent + trial`, with agents 1–10 and trials 1–25. Each is a separate Swift Testing case. To replay a single case, select its argument in Xcode. A failure in the long history identifies the seed, calendar week and day. A failure in the shorter program has a fixed sequence described below.

The seed initializes the repository's SplitMix64 generator. The initial bench max is 100 lb plus 20 lb per agent and a draw of 0–19 lb. Even agents train strength first on a 2.5 lb grid. Odd agents train hypertrophy first on a 5 lb grid. Both use the same exercise four days apart, with separate original volume targets. Strength uses triples and fives. Hypertrophy uses six to twelve reps. A session can miss a set, make up the volume, or use a heavier load. Only the strength session updates the shared max through LiftRules. Both sessions contribute direct observations to the forecast.

Each year includes two breaks, during calendar weeks 3–5 and 25–28. Each related lift has a 35% chance of appearing in a regular week and a 75% chance in a break. The first scheduled day misses twice before the first break. On return, compare a review with and without the ceiling while holding the evidence fixed. An overlap should apply one forecast bounded by the original and current loads. Append a serialized copy of the history in reverse order and check that the forecast and observation count stay identical. The second year begins 365 days after the first. Flag a change of at least 1% of the starting max between one second before that age boundary and the boundary itself.

## Coverage of the long histories

An isolated Swift replay of the V1 predictor completed all 250 histories, covering 26,000 calendar weeks. There were 42,172 direct sessions, 20,877 related sessions and 2,828 skipped second days. Of 1,000 returns, 530 coincided with a miss streak. The largest forecast change at 365 days was 0.0724% of the starting max.

| Return outcome before equipment rounding | Count |
| --- | ---: |
| Lower estimate | 850 |
| Same estimate | 80 |
| Partial increase | 70 |

There were 102 forecasts with no comparable related lift, 125 with one and 773 with two. The history generator uses the suggested loads to simulate work. These counts describe how often each path ran and cannot establish how accurately the forecast predicts a real lifter.

## Scheduled days and device replay

Each seed also runs a three-week SwiftData fixture with both bench days and an unweighted pull-up. It isolates the shared estimate from the cap by prescribing two sets of six on day one, then either six or ten reps per set on day two. Both days log six reps per set with two reps left. The load is 10 lb above plan except in trial two, which logs the planned weight. This holds the direct evidence constant while the higher target misses. A warmup on the first Friday cannot turn that miss into a pass. Every fifth trial skips the second Friday. Every fourth eligible high-target trial adds a working set that brings volume past 90%. Only two actual misses qualify.

Check that the Monday plan stays intact, that the Friday ceiling holds through a break, that reopening produces the same weights and that earlier synchronized weeks stay equal. Trial two (seeds 102, 202, …, 1002) specifically checks that a five-pound decrease already shown in the preview stays a single step when the lifter starts after a three-week gap.

Trial one for each agent also starts the return offline with WatchActions. Two in-memory stores exercise the iPhone referee and Watch replica. Compare loads, original volume, the frozen forecast and logged feedback before applying the answer. Deliver the same completion twice and compare both copies after reconnecting. The two-year loop uses value calculations for speed. The smaller fixture exercises persistence and device messages, without simulating the radio link or physical devices.

## Return checks

For every return, the reviewed max must be within 80–102% of the starting max. It must be at least the time-only estimate and at most the projection before the increase limit. These tests also check that a repeated sync preserves the signal weights, forecast and number of observations.

## Original simulator result

Swift Testing reported **250 passed, 0 failed and 0 incomplete** in 8.905 seconds on the iOS Simulator. All ten simulated lifters completed all 25 seeds. The checks found no day-specific cap on the other day, repeated reduction, annual jump of 1% or more, disagreement on replay or change to earlier workout records. There were no failing seeds to minimize.

The device checks in these 250 trials use the active program's own history. A separate [cross-program test](../PowerJack/PowerJackTests/AdaptiveWatchTests.swift) exposed a missing return prompt and empty bench weight when SwiftData recreated the Watch program and lost its transient history. To reproduce, finish one PowerJack week on the phone, start a new program six weeks later and send only the new program to an empty Watch store.

The Watch now restores the prior history by program ID at both entry points. With the in-memory copy deliberately cleared before each, all three starts passed on rerun (phone, Watch Yes and Watch No). The tests verified that declining survived reconnection and a replayed return contributed one observation. A legacy Watch message without a decision also passed. Neither suite measures the reliability of WatchConnectivity on physical hardware.
