# Upgrade tests

Every earlier version of PowerJack must upgrade to the latest one without losing or breaking anything. Two layers check this.

## Unit tests (every PR)

`PowerJackTests/Upgrade/UpgradeTests` opens each store in `PowerJackTests/UpgradeFixtures` with today's model, seeds it like the app's launch, and checks:

- the lifter's programs, finished workouts, logged sets, weights and reps, feedback, volume history, own exercises and own templates are all still there,
- the running workout can be finished and the program moves on,
- the first screen shows the upgraded program.

Each `upgrade-<version>.store` is the real store that version saved after training with it, and `upgrade-<version>.json` lists what it held.

## Full upgrade (PRs into staging)

`.github/workflows/upgrade-tests.yml` runs the "Upgrade tests" check. For every earlier version (`versions.sh`: each commit on main that set a new version, tagged `v<version>`, plus the tips of staging and prod) it:

1. builds that version and installs it fresh on a simulator, then opens it, so it creates and seeds its own store,
2. trains with it through `UpgradeFixtureWriter.swift`, which is copied into that version's tests: a finished program from a built-in template, plus the lifter's own exercise and template with week 1 done and week 2 mid-workout,
3. installs the new version over it, keeping the data like an App Store update, and opens it, which upgrades the store (it fails if the app quits),
4. copies the upgraded store off the simulator.

Then one run of `InstalledUpgradeTests` checks every upgraded store with the same checks as the unit tests.

Versions are split over four runners. PRs into main run it only when they change the upgrade tests.

### Snapshots

Steps 1 and 2 give the same result every time for a version, so each version does them once. Right after training, its whole data container (store, settings and files, as the old version left them) is saved as a snapshot in the Actions cache, named by `snapshot-name.sh`: the commit plus a hash of `UpgradeFixtureWriter.swift` and that version's patch. A later check installs the new version, puts the snapshot's container in place before its first launch, which is the data an App Store update keeps, and goes on from step 3. A version without a snapshot gets the full steps 1 to 4 and leaves a snapshot behind.

- Every day at 08:00 UTC a run on main makes snapshots for new versions only.
- On Sundays that run builds every version again from scratch, upgrades the real installed app from each one, and replaces the snapshots. It's the full check of the snapshots.
- Run the workflow by hand with mode `fresh` to do the same now, or `snapshots` to fill in missing ones.
- Changing `UpgradeFixtureWriter.swift` or a patch renames the snapshots it affects, so they're built again.

A release PR into staging comes from its own `release/<version>` branch (see Releases in the top README), so merges to main don't move it or restart its checks. It also waits while it's a draft. Mark it **Ready for review** when you want to release: that runs every upgrade, and any later push to the PR runs them again. The Unit tests check waits the same way.

`UpgradeFixtureWriter.swift` has to compile against every version back to 1.0, so it only uses APIs that 1.0 already had.

A version that no longer builds with CI's Xcode gets the smallest fix that makes it build in `patches/<version>.patch`. A patch must never change how data is saved. 1.0 was built with a newer Xcode than CI's, so `patches/1.0.patch` adds the TipKit defaults and the widget bundle ID that 0.1.0 has. 1.0.114 never built (#319 and #328 landed together), so `patches/1.0.114.patch` applies the one-line fix that 1.0.115 shipped.

## Adding a fixture

When a version changes the saved model, add its store to the unit tests: run the Upgrade tests workflow, download the `upgrade-results-*` artifacts, and copy that version's `upgrade-<version>.store` and `.json` into `PowerJack/PowerJackTests/UpgradeFixtures`.

## Running it locally

```bash
udid=$(xcrun simctl create "Upgrade" "iPhone 17 Pro")
scripts/upgrade/versions.sh HEAD | tail -3 | scripts/upgrade/upgrade-test.sh "$udid" upgrade-results
```
