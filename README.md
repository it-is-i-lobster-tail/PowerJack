# PowerJack

A lifting app for people who already know their way around the gym and want every session to count toward building muscle.

**Simple.** Open it, see today's workout, and lift. Nothing gets between you and the next set.

**Focused on your goals.** Your program is built around what you're training for, so every workout has a purpose.

**Personal and private.** Your training is yours. No accounts, no ads, no tracking. See the [privacy policy](PRIVACY.md).

**Progresses with you.** As you get stronger, your program moves with you, and it adapts when life or recovery calls for it.

**Made your way.** Shape your programs, templates and exercises until they fit how you like to train.

**Free and open source.** PowerJack is free, and the code is here under the [MIT License](LICENSE).

## Building

PowerJack is a native SwiftUI app for iPhone and Apple Watch with no third-party dependencies.

1. Open `PowerJack/PowerJack.xcodeproj` in Xcode 27 or later.
2. Select the `PowerJack` scheme and an iPhone simulator (iOS 27 or later).
3. Build and run with ⌘R. Run the tests with ⌘U.

For the watch app, select the `PowerJackWatch` scheme and a paired Apple Watch simulator. Simulators aren't signed in to iCloud, so turn on the scheme's `-demoProgram hypertrophy` launch argument (or use `strength` or `powerjack`) to start a program on the watch itself.

## Cardio with Wind Run

With [Wind Run](https://github.com/it-is-i-lobster-tail/wind-run) on the iPhone, Add Exercise offers **Cardio**: a run between lifts, either one of Wind Run's saved workouts or a plain run by time or distance. It has no sets, no progression and no volume, and it counts toward finishing the workout like any exercise.

- Starting the workout hands each cardio step to Wind Run as a PowerJack Run, a file in the App Group the two apps share (`group.com.stanleycloud.shared`, `Shared/Sync/PowerJackRun.swift`, the same file in both apps). A step added mid-workout is handed over then. No network or iCloud is needed.
- Finishing the exercise before a cardio step opens Wind Run on that run (`windrun://powerjack-run?id=…`), and ends the rest Live Activity and the watch's strength session, as Pause Workout does. A swipe to the step doesn't; its page has **Open Wind Run**.
- Whenever PowerJack comes to the front, a run Wind Run saved marks its step done with the run's time and distance, and the workout moves on (`PowerJackRunBridge`). Skipping the step, or finishing the workout without it, takes it off Wind Run. Done and skipped are final, and the first result wins.
- With iCloud Backup on, the runs also go to the lifter's private iCloud database in the container both apps share, `iCloud.com.stanleycloud.Shared`, as plain records in a `PowerJackRun` zone (`PowerJackRunCloud`, the same file in both apps, on `CKSyncEngine`). A run finished on the watch with the iPhone left behind comes back that way. It starts only once there's a cardio step.
- The new fields (`cardio…Value` on `TemplateExercise` and `WorkoutExercise`) are all optional. An older version shows a synced cardio step as a "Cardio" exercise with no sets.

## Contact

Questions, ideas or bugs: [open an issue](https://github.com/it-is-i-lobster-tail/PowerJack/issues)

## Releases

Before distributing the movement catalog update:

- [ ] After CI prepares the Development schema, confirm the new Exercise fields, Joint, JointMovement and ExerciseJointAction records and their relationships in CloudKit Console.
- [ ] Deploy the additive schema changes to Production in CloudKit Console before distributing the TestFlight or App Store build.

Xcode Cloud builds every release. Merging a pull request into a branch is all it takes:

- **main** builds for the internal testers ("Alpha" workflow).
- **staging** builds for the external TestFlight group ("Beta" workflow). It takes pull requests from a release branch (or main).

To release, copy main into a release branch and open the pull request into staging from it:

```bash
git fetch origin main
git push origin origin/main:refs/heads/release/1.0.140   # the version on main
```

The release branch stays put while main keeps taking merges, so the release checks (about 1.5 hours) run once instead of restarting on every merge. A fix found during a release goes into main first; then cut a new release branch from main. Merge the release pull request with a merge commit, never squash.

Each merge into main raises the patch version and tags it `v<version>`, so a TestFlight build's version shows which main commit it came from. Xcode Cloud sets the build number. Each build's TestFlight "What to Test" notes list the changes it brings in; `PowerJack/ci_scripts/ci_post_xcodebuild.sh` writes them from the commit titles. To ship to the App Store, submit a tested Beta build in App Store Connect.
