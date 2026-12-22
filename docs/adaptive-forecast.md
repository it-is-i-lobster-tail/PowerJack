# Forecasting a return to a lift

[AdaptiveForecast.swift](../PowerJack/PowerJack/Features/Programs/Models/Progression/Lift/AdaptiveForecast.swift) estimates the starting max at the first workout back. The same rule applies to every gap of at least 14 days. The app saves this estimate at Start and leaves the active workout alone. See [planning and scheduled-day limits](adaptive-progression.md) for how the estimate becomes a working weight.

## Observation and weighting decisions

A training observation is one return to the target after at least 14 elapsed days. The outcome is the session estimate from all completed working sets with the session's last-set RIR, independent of what the planner prescribed. It is an estimated max. A measured maximal single would require a separate observation source. The current session, future sessions, warmups and personal bests supply no outcome when making a forecast.

The model works on one lifter's history at a time. Keep one observation per target and return timestamp, with earlier outcomes available to later predictions. A saved prediction fixes the inputs as of Start. For histories without a saved prediction, reconstruct the prediction using only earlier sessions and the preceding direct performance as the starting estimate. These reconstructions cannot recover an unrecorded manual max or every historic planner choice.

The age of a return is elapsed time since the observation. Within the last 365 days normalize a logarithmically decreasing score to 75% total. Split 25% equally across returns aged 365 days or older. With only one group, leave the absent group's allocation unspent. With neither, use the prior alone. Preserve actual gaps, including in sparse histories. Descriptive averages divide by the available mass. These weights never change within-session set averages.

For learning, the effective number of observations equals the sum of the age scores, limited so no single return supplies more than one observation's precision. Divide this amount among returns in the allocated proportions. Each age score is `0.75 − 0.5 × log(1 + min(days, 365) / 30) / log(1 + 365 / 30)`. This makes a lone observation's strength decrease smoothly from 0.75 to 0.25. When one of several returns crosses the 365-day boundary the fixed allocation can still cause a discontinuity.

## Evidence and policy before held-out replay

Three peer-reviewed meta-analyses informed the direction of the model. [Bosquet et al.](https://pubmed.ncbi.nlm.nih.gov/23347054/) reported a duration-dependent loss of strength after stopping training. [Haugen et al.](https://pubmed.ncbi.nlm.nih.gov/37582807/) found specificity by training modality. [Quantifying the Generality of Strength Adaptation](https://pubmed.ncbi.nlm.nih.gov/36396899/) found smaller gains on untrained strength tasks. These group effects cannot identify an individual's weekly decline, a dumbbell-to-barbell coefficient or a safe percentage increase. All numerical choices below are provisional engineering estimates. The 14-day trigger and age allocations come from the product requirements.

* **Time alone.** Reduce the starting estimate by one percentage point per elapsed week past the first, up to 20%. At the 14-day trigger the reduction is 1%. At six weeks it is 5%.
* **Related work.** Compare every estimate during the absence with that source's own last estimate at or before the last direct session. A missing baseline supplies no signal. Bound each change to ±25% and average changes within a source with a one-week half-life. Weight sources by squared structural similarity and the fraction of weeks trained, requiring at least three distinct weeks for full consistency. Discount a stale latest observation or old baseline exponentially. The strongest source determines the maximum confidence, reaching full credit at 0.9 similarity and sustained fresh work. Divide confidence by one plus the combined variance within and between sources in units of a five-point spread squared. A falling weighted mean or no useful evidence returns the time-only result.
* **Transfer.** Fit a Gaussian slope separately from each source to this target. Start at 0.5 transfer with eight observations of a 10% change worth of prior precision. The regressor is the source's fractional change. The response is the direct return relative to the frozen starting max, bounded to ±15%. Share one return's precision across sources in proportion to their evidence, discount weak evidence and cap each source's leverage at that of a 10% change. Limit the fitted slope to [0, 1]. This is a predictive association. Multiple simultaneous changes cannot establish causality.
* **Uncertainty.** Keep signed error, mean absolute percentage error and coverage separate. Signed error is 100 × (forecast − observed) / observed. For each method use a provisional nominal 90% interval on this error scale, ±1.645 times the historical root mean square error, with four prior errors of four percentage points each. Clip extreme errors at 30 points only for this variance estimate. Add up to two points for low confidence and the weighted spread of the related changes in percentage points. The time-only comparator gets the same low-confidence allowance and uses its own past errors. Score coverage using the width frozen before the return.
* **First prescription.** Blend the time-only decline with the nonnegative transferred gain using confidence. A positive projection can increase the max only above 0.5 confidence and below 12 points of uncertainty. Taper to full eligibility at 0.8 confidence and eight points of uncertainty. Apply at most half the projected gain and at most 2% on the first return. Low confidence can still permit a hold. Strength percentages and equipment rounding are applied later.
* **Evaluation.** Use the same chronological held-out returns for both methods. Report sample counts, signed bias, mean absolute error and interval coverage separately for sparse, stable, falling, improving and conflicting histories. Check that fallback matches time alone without valid comparisons and that no increase exceeds its bound. Compare halved and doubled prior strength, slower and faster decline, and lower and higher caps. Keep the preset gates fixed during evaluation. Synthetic data exercise model behavior and cannot establish real-world accuracy.

## Replay results

The original run of `PowerJackTests/AdaptiveForecastCalibrationTests` produced these results. The score is the reviewed 1RM before equipment rounding or any scheduled-day cap. The two methods receive identical starting maxes and observation dates. All records used here are constructed examples. There are no measurements of true one-rep maxes.

### Existing repository fixtures

The test replays the five hand-written workouts in `ChartSearchFixture` and the simulated training year in `SimulatorTrainingHistory` as read by the chart tests. Each starting max is the previous direct session estimate. Comparisons use the catalog similarity graph for known movements. For each eligible return, the prefix excludes all sessions at or after the observation time. Session estimates use `LiftRules` with completed sets and the available last-set RIR. This checks the forecast in isolation. Planner behavior, including protection for a met plan, is tested separately.

| Fixture | Returns | Bias | MAPE | Coverage | Time-only bias | Time-only MAPE | Time-only coverage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Hand-written log | 3 | −7.546% | 7.546% | 66.67% | −7.546% | 7.546% | 66.67% |
| Simulator year | 15 | −7.757% | 9.448% | 73.33% | −8.204% | 9.894% | 53.33% |

Both methods tended to underestimate these examples. The simulator comparison shows a small reduction in mean absolute percentage error and coverage well below the nominal 90%. Results are specific to these fixtures and the simulator calendar used for the run.

### Public workout histories

A separate replay used 31,953 mapped working sets from seven previously reviewed exports. The Hevy sources were [canonat2326](https://github.com/canonat2326/Can-Onat-Yaren-DSA-210-Project/blob/839499864d1845ad84774d6a8e9de57b1287e54e/workout_data.csv), [cagdaskahraman](https://github.com/cagdaskahraman/DSA_210_Project/blob/c2fc942c3950bf7054cfe3919063fd6f5825d4b2/Dsa_210/workout_data.csv), [NathanN-275](https://github.com/NathanN-275/Lifting-stats/blob/6311e7ac26e306e98d0e7b01d3a8ef67c549d5fa/workout_data.csv), [jcon242](https://github.com/jcon242/gym-project/blob/cbb2d3f4c13f89152a764c06d301ab1964c6907b/data/gym.csv) and [Winston52Gao](https://github.com/Winston52Gao/health-and-weight-training-metrics/blob/7c787b2f7a8837fa840c92f2788abe8f1cc3f669/data/cleaned%20workouts.csv). The Fitbod sources were [JaredHutchinson](https://github.com/JaredHutchinson/ML_Exercise_Routine/blob/27c014a6f392d08bb655b1c574a8bfc3c578c557/WorkoutExport.csv) and [joecummings](https://github.com/joecummings/fitbod_data_exploration/blob/010fb0b38176043aacd3021526bea23d4c8aa5e1/WorkoutExport.csv). The app includes no public logs.

Each person started with empty history. Group each mapped exercise by day, exclude marked warmups and unweighted work, and use the prior direct session as a proxy for the starting max. Score all predictions on each day before adding any of its observations. Use the working-set estimate as the outcome. These logs contain neither the original PowerJack prescription nor a measured max. A gap may be missing data.

| Gap since last direct work | Returns | V1 MAPE | Time-only MAPE | V1 median absolute percentage error | V1 interval coverage |
| --- | ---: | ---: | ---: | ---: | ---: |
| 14–89 days | 1,497 | 12.26% | 12.32% | 7.24% | 85.70% |
| 90 days or longer | 388 | 26.97% | 27.56% | 16.89% | 59.79% |
| All | 1,885 | 15.29% | 15.46% | 8.45% | 80.37% |

The day-90 split is for reporting only. The same forecast runs throughout. The small pooled difference cannot establish a population benefit. One person supplied 217 of 388 long returns. The nominal 90% interval missed many long returns, and uncertainty remains high. These retrospective results do not show that a particular weight would improve the workout.

### Synthetic comparison

For each group, six simulated lifters repeat 16 six-week absences. Four initial returns establish history, then each of the next 12 predictions is scored before revealing that outcome to the model. The test rotates a fixed list of direct changes for each group. The outcomes are independent of the prescription. The synthetic examples are correlated. No clinical or population-level inference follows from them.

All numbers except counts are percentages. MAPE is mean absolute percentage error. Coverage counts outcomes inside each method's own nominal 90% interval.

| History | Returns | Bias | MAPE | Coverage | Time-only bias | Time-only MAPE | Time-only coverage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sparse | 72 | −1.535 | 3.741 | 100 | −1.535 | 3.741 | 100 |
| Stable | 72 | +0.818 | 3.059 | 83.33 | −4.223 | 4.940 | 95.83 |
| Falling | 72 | +0.393 | 3.701 | 100 | +0.393 | 3.701 | 100 |
| Improving | 72 | −1.583 | 3.959 | 100 | −6.960 | 6.960 | 81.94 |
| Conflicting | 72 | +1.574 | 2.493 | 100 | +0.232 | 1.926 | 100 |
| **All** | **360** | **−0.067** | **3.390** | **96.67** | **−2.419** | **4.254** | **95.56** |

Time alone performed better on conflicting signals. In those scenarios the partial credit for continued training led to overestimates. Stable histories had low coverage despite better absolute error. The intervals are provisional. More realistic held-out data would be needed to calibrate them.

Sensitivity checks kept all other settings fixed.

| Variant | Bias (%) | MAPE (%) | Coverage (%) |
| --- | ---: | ---: | ---: |
| Prior of 4 returns | −0.084 | 3.398 | 96.67 |
| Prior of 16 returns | −0.041 | 3.393 | 96.67 |
| Decline of 0.5% per week | +1.400 | 3.864 | 95.56 |
| Decline of 1.5% per week | −1.532 | 3.634 | 94.44 |
| Gain cap of 1% or 3% | −0.067 | 3.390 | 96.67 |

The prior made little difference in this sample. The weekly decline changed both the size and sign of the mean error. The gradual gains never reached even the 1% cap after the uncertainty adjustment. A separate test (`gainCeilings`) verifies that a sustained 20% step change on a close match can reach each cap, while keeping the first prescription below the projected gain. These examples cannot establish which cap is best.
