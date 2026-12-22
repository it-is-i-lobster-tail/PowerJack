//
//  FAQ.swift
//  PowerJack
//

import Foundation

// The questions and answers shown under Settings > FAQ, grouped by topic.
struct FAQ {
    struct Topic: Hashable {
        let title: String
        let entries: [Entry]
    }

    struct Entry: Hashable {
        let question: String
        let answer: [Part]
        var sources: [Source] = []
    }

    /// A paragraph of an answer, one of its diagrams, or a screenshot. Paragraphs can be written as plain strings.
    enum Part: Hashable, ExpressibleByStringLiteral {
        case text(String)
        case figure(Figure)
        case screenshot(Screenshot)

        init(stringLiteral text: String) {
            self = .text(text)
        }
    }

    /// The diagrams that explain how training progresses, drawn by `FAQFigure`.
    enum Figure: Hashable, CaseIterable {
        case repSteps
        case weeklyLoop
        case block
        case programLengths
        case hypertrophy
        case strength
        case powerJack
        case pain
        case breaks
    }

    /// A screen with the control to use circled. Its image set has light and dark versions,
    /// so it matches the appearance the person is using.
    struct Screenshot: Hashable {
        /// The image set's name in Assets, like "FAQ/fade-controls".
        let image: String
        /// What the screenshot shows, read by VoiceOver.
        let description: String
    }

    struct Source: Hashable {
        let title: String
        let url: URL
    }
}

extension FAQ {
    /// The entries asking these questions, in the same order.
    static func entries(for questions: [String]) -> [Entry] {
        let entries = Dictionary(topics.flatMap(\.entries).map { ($0.question, $0) }) { first, _ in first }
        return questions.compactMap { entries[$0] }
    }

    static let topics: [Topic] = [
        Topic(title: "About PowerJack", entries: [
            Entry(
                question: "What is PowerJack?",
                answer: [
                    "PowerJack is a lifting app that plans your workouts. Choose a program, log what you lift and rate how each exercise feels. PowerJack uses that to plan next week's weights, reps and sets.",
                    "A rep is one full movement, like one squat. A set is a group of reps you do before resting.",
                ]
            ),
            Entry(
                question: "Why was PowerJack made?",
                answer: [
                    "To help you decide what to lift next. Say you finish a set and could easily do three more reps. Should you add weight or do more reps next week? PowerJack uses your goal and your workout history to make that call.",
                ]
            ),
            Entry(
                question: "Where does the name come from?",
                answer: [
                    "It combines powerlifting with getting “jacked.” Powerlifters train for strength in the squat, bench press and deadlift. Getting jacked means building bigger muscles, also called hypertrophy.",
                    "Choose Strength to lift heavier weights, Hypertrophy to focus on muscle growth or PowerJack to train for both.",
                ]
            ),
            Entry(
                question: "Who is PowerJack for?",
                answer: [
                    "Lifters 18 and older who know how to do their lifts with good form. You can use it for your first program or after years of training.",
                    "PowerJack doesn't teach technique. If you're new to lifting, learn the movements with a coach first.",
                ]
            ),
            Entry(
                question: "Is it based on research?",
                answer: [
                    "Yes. Research on muscle growth and strength helps guide how many sets you do each week, how hard you push each set and how long you rest.",
                ],
                sources: [
                    Source(
                        title: "Schoenfeld 2017: weekly sets and muscle growth",
                        url: URL(string: "https://doi.org/10.1080/02640414.2016.1210197")!
                    ),
                    Source(
                        title: "Schoenfeld 2017: light vs heavy weights",
                        url: URL(string: "https://doi.org/10.1519/JSC.0000000000002200")!
                    ),
                    Source(
                        title: "Schoenfeld 2021: reps for size and strength",
                        url: URL(string: "https://doi.org/10.3390/sports9020032")!
                    ),
                    Source(
                        title: "Currier 2023: training for strength",
                        url: URL(string: "https://doi.org/10.1136/bjsports-2023-106807")!
                    ),
                    Source(
                        title: "Robinson 2024: how close to failure",
                        url: URL(string: "https://doi.org/10.1007/s40279-024-02069-2")!
                    ),
                    Source(
                        title: "Pelland 2026: weekly sets and training days",
                        url: URL(string: "https://doi.org/10.1007/s40279-025-02344-w")!
                    ),
                    Source(
                        title: "Schoenfeld 2016: longer rests between sets",
                        url: URL(string: "https://doi.org/10.1519/JSC.0000000000001272")!
                    ),
                    Source(
                        title: "Spiering 2021: what it takes to keep muscle",
                        url: URL(string: "https://doi.org/10.1519/JSC.0000000000003964")!
                    ),
                    Source(
                        title: "Enes 2024: when more sets stop helping",
                        url: URL(string: "https://doi.org/10.1249/MSS.0000000000003317")!
                    ),
                ]
            ),
            Entry(
                question: "Is my training private?",
                answer: [
                    "Yes. PowerJack saves workouts on your iPhone and can sync directly with your paired Apple Watch. You don't need a PowerJack account. There are no ads, and PowerJack doesn't send your workouts to the developer.",
                    "In Settings > Your Data, iCloud Backup and Save to Apple Health are on by default. Health asks permission to save workouts. You can also let PowerJack read your earliest strength workout date to estimate your lifting level.",
                    "When you start a workout with a run or add a run mid-workout, PowerJack shares the run plan with Wind Run, including any time or distance goal. Save the run there to send your time and distance back.",
                ]
            ),
        ]),
        Topic(title: "Using PowerJack", entries: [
            Entry(
                question: "How do I get started?",
                answer: [
                    "1. Open Programs and tap +. Under Program Length, choose how long to train, such as 6 weeks.",
                    "2. Tap Template. Choose Hypertrophy to build muscle, Strength to lift heavier weights or PowerJack for both.",
                    "3. A template lists one week's workouts. Choose one you can follow most weeks. A three-day template gives you three workouts a week for all 6 weeks.",
                    "4. Tap Start Program, then Start Workout. PowerJack uses what you log this week to plan next week.",
                ]
            ),
            Entry(
                question: "Which kind of program should I choose?",
                answer: [
                    "Choose Hypertrophy to build muscle. You'll usually do more reps with lighter weights. A rep is one full movement. A set is a group of reps.",
                    "Choose Strength to lift heavier weights on main lifts like squats and bench presses. You'll do sets of 5 or 3 reps on those lifts.",
                    "Choose PowerJack for both. The first scheduled session for a main lift each week focuses on strength. A second session for that lift focuses on building muscle.",
                ]
            ),
            Entry(
                question: "What's the difference between a template and a program?",
                answer: [
                    "A template is a weekly plan you can reuse. It lists the exercises for each day.",
                    "A program follows that plan for the number of weeks you choose. It tracks what you lift and adjusts your workouts each week. Editing the template won't change a program you've started.",
                    "You can run one program at a time. Choosing Stop and Start ends your current program and keeps your logged workouts.",
                ]
            ),
            Entry(
                question: "Can I build my own template?",
                answer: [
                    "Yes. In Templates, choose a program type and tap +. Choose Build for Me for a suggested plan or New Template to build your own.",
                    "Give your template a name, choose 2 to 6 workouts per week and pick 1 to 4 Focus Muscles. These are the muscles you want to grow most.",
                    "Tap Build Workouts and add at least one exercise to each day. Your draft saves automatically. Once it's complete, you can choose it when starting a program.",
                    "Swipe an exercise to edit it, replace it with Change or remove it with Trash. Touch and hold to move it. Copy Day repeats a workout on another day. Swap Day trades two days.",
                    "To group exercises, swipe one and tap Superset. Add another to the same group. Tap the group to edit it or swipe and tap Unstack to separate the exercises.",
                ]
            ),
            Entry(
                question: "What happens during a workout?",
                answer: [
                    "Start with any warmups. These are lighter practice sets. The working sets that follow count toward your progress.",
                    "If Weight is blank, start light. If that felt too easy, try a slightly heavier weight next set. BW means body weight alone.",
                    "On a hypertrophy lift, stop with about 2 good reps left. The rep count is an estimate. With 8 planned, stop at 6 if you have 2 left. Still have 4 left at 8? Keep going until you have 2 left. In a lighter week, leave at least 3.",
                    "Look for “Next” under Working Sets. That marks a strength lift. Do the planned reps, then report how many you had left. PowerJack programs mix both types of lifts. A one-time substitute hides “Next,” but for a strength lift you still do the number shown in Reps.",
                    "Enter the weight and reps you actually did. Tap the circle to log the set. A green checkmark confirms it. When the rest timer says “Start set,” begin the next set.",
                    "After each exercise, report how many more good reps you could have done on your last set and whether anything hurt. For timed holds, report how much longer you could have held.",
                    "On Review, tap an exercise to return to it. Check for missing sets before you tap Finish Workout. PowerJack skips any sets you haven't logged.",
                ]
            ),
            Entry(
                question: "What if I can't do an exercise today?",
                answer: [
                    "Open the ••• menu before logging your first working set. Choose One-Time Substitute to swap just for today. Change Exercise replaces the exercise for the rest of the program and leaves your template alone.",
                    "Skip Exercise skips the remaining sets. Skip Workout ends today's workout. Sets you've logged stay in your history.",
                    "To undo a skip, choose Restore Exercise before finishing the workout. For a skipped workout, tap its day under Progress and choose Restore Workout. You can do this only during the same program week with no workout in progress.",
                ]
            ),
            Entry(
                question: "How do rest times work?",
                answer: [
                    "The timer runs between sets. After the last set, move to the next exercise. In a superset, do one set of each exercise, then rest between rounds.",
                    "More tiring exercises have a higher fatigue level and longer rests. Change times by fatigue level in Settings > Personalization > Rest Between Sets. To set a different time for one exercise, edit that exercise.",
                ]
            ),
            Entry(
                question: "Can I share a template or an exercise?",
                answer: [
                    "Yes. Open a template or an exercise you made and tap Share. When both options appear, choose Share Link or Share File. A template includes its exercises. Neither option shares your workout history.",
                    "The other person can review everything before adding it. For a different exercise with the same name, they can choose Use Mine or Keep Both.",
                ]
            ),
            Entry(
                question: "Can PowerJack remind me to lift?",
                answer: [
                    "Yes. Turn on Preview Reminders in Settings > Personalization and allow notifications. To get a reminder for a weekday, you need to have trained that day in at least 5 of the last 6 weeks, with start times within two hours of each other.",
                    "Your preview arrives three hours before your usual start. For workouts before 9 a.m., it comes the night before at the time you choose under Evening Reminder. Tap the preview to see the workout.",
                ]
            ),
            Entry(
                question: "Does it work on Apple Watch?",
                answer: [
                    "Yes. Start a program on your iPhone. It syncs directly with your Apple Watch even with iCloud Backup off.",
                    "On your watch, you can start or resume a workout, log sets, rate exercises and finish the workout. Away from your phone? Your watch saves changes and sends them when the devices reconnect.",
                ]
            ),
            Entry(
                question: "What can I change in Settings?",
                answer: [
                    "In Appearance, choose Light or Dark. System follows your iPhone's setting. Keep Screen On keeps your iPhone lit during a workout while PowerJack is open.",
                    "In My Gym, choose pounds or kilograms, set up equipment and manage your exercises.",
                    "In Personalization, choose your lifting level, weight adjustments after breaks, rest times, timer alerts, workout reminders and hints. You can show the timer on your Lock Screen and in the Dynamic Island.",
                    "In Your Data, manage iCloud Backup, save workouts to Apple Health or import past workouts. To save a copy of your history, tap Export Workout History, then Export.",
                ]
            ),
        ]),
        Topic(title: "Exercises and Equipment", entries: [
            Entry(
                question: "How do I find an exercise?",
                answer: [
                    "Search by name, muscle or equipment. Try “incline db press” for an incline dumbbell press or “rear delts” for the backs of your shoulders.",
                    "With Apple Intelligence available, try “shoulders, no bench” and tap Search. PowerJack can use it to narrow down weak matches.",
                ]
            ),
            Entry(
                question: "Can I add my own exercise?",
                answer: [
                    "Yes. In exercise search, tap + or type a name and tap Add below the results. Choose the equipment. For Primary Muscle, pick the muscle the exercise works most. Tap Save.",
                    "PowerJack looks for similar lifts by name. To choose your own matches, open Advanced Data > Moves Like.",
                    "Find exercises you added or imported in Settings > My Gym > My Custom Exercises.",
                ]
            ),
            Entry(
                question: "Can I delete an exercise I made?",
                answer: [
                    "Yes, when nothing uses it. Open it in Settings > My Gym > My Custom Exercises, tap the trash icon, then tap Delete Exercise. You can't delete built-in exercises.",
                    "For an exercise with history or a place in a template or program, tap Archive to hide it from search and keep its history. To bring it back, go to Settings > My Gym > Archived Exercises, swipe on it and tap Unarchive.",
                    "To combine two exercises, tap Merge Into Another Exercise and pick the one to keep. PowerJack moves the sets, updates your templates and programs, then deletes the original exercise. You can't undo a merge.",
                ]
            ),
            Entry(
                question: "How does equipment work?",
                answer: [
                    "In Settings > My Gym > Equipment, uncheck what you don't use. PowerJack stops suggesting exercises that need it and lists them last in search. You can still pick them.",
                    "Tap Create equipment to add your own. To remove it, tap its name, then Delete Equipment. Choose a replacement for any exercises that use it. You keep their logged sets.",
                ]
            ),
            Entry(
                question: "How does PowerJack pick my weights?",
                answer: [
                    "Go to Settings > My Gym > Equipment and tap an item's name. The Loads setting applies to the whole type. For example, Barbell and EZ Bar share it.",
                    "For regular jumps, choose Even Steps, then pick the smallest jump under Load Step. Count the bar and all plates together. Adding 2.5\u{00A0}lb per side means a 5\u{00A0}lb step.",
                    "For a fixed list, choose Only These Weights. Enter each weight under Add Weight and tap Add.",
                    "Both settings use the weight per hand for dumbbells and kettlebells. For two 20\u{00A0}lb dumbbells, enter 20\u{00A0}lb. Going from 20 to 25\u{00A0}lb per hand is a 5\u{00A0}lb step.",
                    "A big jump in weight can mean fewer planned reps at first. Your plan builds them back up over time.",
                ]
            ),
        ]),
        Topic(title: "Data and Charts", entries: [
            Entry(
                question: "What does the Data tab show?",
                answer: [
                    "Data shows your strength, recent records, sets per muscle and workout history. Tap This week to open your workout calendar.",
                    "Tap the new records count to see records from the last 30 days that still stand. PowerJack tracks your heaviest weight at each rep count and your most reps at each weight. This includes weight you add to bodyweight exercises. For timed holds, it also tracks your longest hold at each weight.",
                    "Open a chart and use the bar at the top to change the dates. On a graph with dates, spread two fingers to zoom in and drag sideways to see other dates. Tap the expand button for a full-screen view.",
                ]
            ),
            Entry(
                question: "How do I find a chart?",
                answer: [
                    "In Data, search for an exercise, a muscle or a comparison. Try “bench last 3 months”, “squat vs deadlift” or “rear delt sets”.",
                    "Try “bench weight vs reps” to see the weights and reps you logged together. Tap Open in Custom Graph to edit or save the graph.",
                    "For a single number, try “bench estimated max”. Tap the answer to open the exercise.",
                    "You can also tap a recent search or a suggestion below the search field.",
                ]
            ),
            Entry(
                question: "Can I keep my favorite charts?",
                answer: [
                    "Yes. Tap the star on a chart to keep it in Favorites in Data. It remembers your date range and view. For a custom graph, save it first, then tap the star.",
                ]
            ),
            Entry(
                question: "Can I bring in my history from another app?",
                answer: [
                    "PowerJack imports workout CSV files from FitNotes only. In FitNotes on iPhone, go to Settings > Backup & Export > Export CSV. Choose workout data and save it to iCloud Drive. PowerJack can't read a FitNotes backup file.",
                    "Go to Settings > Your Data > Import Data > FitNotes. Tap Choose FitNotes CSV and select the file. For each exercise, confirm the match, pick another exercise, create one or skip it. Tap Import.",
                    "Imported sets appear in your charts. Sets from the last 12 weeks can help PowerJack estimate your starting max for a strength lift. Importing the same file again skips sets you already have.",
                ]
            ),
            Entry(
                question: "Can I remove imported sets?",
                answer: [
                    "Yes. Go to Settings > Your Data > View Imported Data. Tap Select, choose the sets, then tap Delete twice to confirm.",
                    "This removes the sets from your iPhone and your charts. With iCloud Backup on, the deletion also syncs to iCloud. To bring the sets back, import the original file again.",
                ]
            ),
            Entry(
                question: "What does Clear Local Cache do?",
                answer: [
                    "It clears the data PowerJack keeps on your iPhone to open charts faster. Your workouts stay on your phone. PowerJack rebuilds the charts the next time you open Data.",
                ]
            ),
        ]),
        Topic(title: "How Progression Works", entries: [
            Entry(
                question: "How does PowerJack plan my next week?",
                answer: [
                    "Once you finish or skip the last workout of the week, PowerJack automatically plans the next week. It uses the sets you logged and how you rated each lift.",
                    .figure(.weeklyLoop),
                    "On a strength lift, do the planned reps. On a hypertrophy lift, use the rep count as a guide and stop when you reach the goal for reps left.",
                ]
            ),
            Entry(
                question: "What does \"reps left\" mean?",
                answer: [
                    "Reps left means how many more reps you could have done with good form. If you stopped at 8 and could have done 10, you had 2 left.",
                    "On a hypertrophy lift, use reps left to decide when to stop. With a goal of 2 left, stop when you could still do 2 more good reps.",
                    "On a strength lift, stop at the planned count even when you could do more. Rate how many good reps you had left on the last set. That helps PowerJack plan your next weight.",
                ]
            ),
            Entry(
                question: "Why do some weeks feel harder than others?",
                answer: [
                    "Strength and PowerJack programs group weeks into blocks. Your strength lifts build up to more sets, then you get a lighter week.",
                    .figure(.block),
                    "Here’s a strength lift in the first block of a 10-week program. You do 3 sets of 5 in week 1, 4 sets in week 2, then 5 sets in weeks 3 and 4.",
                    "In week 5 you do 3 sets of 5 with less weight. This week doesn’t change your estimated max.",
                ]
            ),
            Entry(
                question: "How long is a block?",
                answer: [
                    "A full block lasts 4 to 7 weeks, including a lighter week at the end. A 10-week Strength or PowerJack program has two 5-week blocks. A 2-week program has no lighter week.",
                    .figure(.programLengths),
                ]
            ),
            Entry(
                question: "Where do my starting weights come from?",
                answer: [
                    "PowerJack uses your one-rep max, the most you can lift once. It uses a max you entered or your latest strength session. Without either, it looks for your best set from the past 12 weeks, including imported sets.",
                    "After a break, PowerJack can also use older sets of that lift to estimate a weight for your return.",
                    "For hypertrophy, PowerJack suggests a starting weight from that max. When the weight is blank, choose one that leaves 2 or 3 good reps.",
                    "For strength, confirm your max when asked. Unsure? Tap I Don't Know, then Work Up by Feel. Do sets of 5, adding weight until you have about 1 good rep left after 5. Use that weight for your working sets of 5.",
                ]
            ),
            Entry(
                question: "How do Hypertrophy programs progress?",
                answer: [
                    "Aim for about 2 good reps left, even when the screen only shows a rep estimate. If it says 8 and you have 2 left at 6, stop and log 6. Still have 4 left at 8? Keep going until you have 2 left.",
                    "PowerJack uses the reps you actually did on each set to plan the next week. Usually the reps go up first, then the weight. You can also gain a set.",
                    .figure(.hypertrophy),
                    "Hypertrophy programs have no scheduled lighter weeks.",
                ]
            ),
            Entry(
                question: "How do Strength programs progress?",
                answer: [
                    "Do the planned reps on strength lifts. After warmups, each block starts with 3 sets of 5 at about 85% of your one-rep max. Stop at 5 and rate your reps left after the last set.",
                    "In odd blocks (1, 3 and so on), add a set of 5 each week up to 5 sets. In even blocks (2, 4 and so on), keep 3 sets of 5 and add one set of 3 each week at about 90% of your max, up to 2 sets of 3.",
                    .figure(.strength),
                    "PowerJack picks up to 4 strength lifts. Barbell back squats, bench presses and deadlifts come first, then the first big lift in each workout. Other lifts use hypertrophy rules, including variations like front squats when back squats are in the plan.",
                ]
            ),
            Entry(
                question: "How fast does my max go up?",
                answer: [
                    "Your estimated one-rep max can rise by up to 3% per strength session for beginners, 2% for intermediate lifters and 1% for advanced lifters. For example, an advanced lifter’s 400 lb max can rise to 404 lb in one session.",
                    "Say you do 3 sets of 5 and have 2 reps left on the last set. Log 5 on each set and rate 2 left once. PowerJack uses 7 reps to estimate your max for each set, then averages the estimates. It counts up to 3 reps left.",
                    "You can change your level in Settings > Personalization > Lifting Level. PowerJack also checks your logged sets, imports and Apple Health strength workouts for lifting history.",
                ]
            ),
            Entry(
                question: "How do PowerJack programs progress?",
                answer: [
                    "Look for “Next” under Working Sets. It marks a strength lift. Do the planned reps, then rate how many you had left. A one-time substitute hides “Next” on a strength lift. Still do the count shown under Reps. For hypertrophy, aim for about 2 reps left even when no goal appears.",
                    "A main lift can switch roles. For example, if you squat twice a week, the first squat workout on your schedule trains strength and the second trains for muscle growth.",
                    .figure(.powerJack),
                ]
            ),
            Entry(
                question: "When will my Hypertrophy lift gain weight instead of reps?",
                answer: [
                    "For an 8–12 rep range, the weight can go up when every set reaches 10 reps. You need at least 8 reps on each set, at least 1 rep left on the last set and a pain rating below Moderate.",
                    .figure(.repSteps),
                    "Here you log two sets at 100 lb each week with 1 rep left and no pain. In week 3 you do 10 and 11 reps. With 5 lb jumps, your next estimates are 10 and 11 at 105 lb.",
                    "Below 200 lb (about 91 kg), one set reaching 85% of the top of the range also counts. For 8–12 reps, that’s 11. So 8 and 11 at 100 lb qualify too. If the next weight would put you below 8, PowerJack waits until every set reaches 12.",
                ]
            ),
            Entry(
                question: "What changes in a lighter week?",
                answer: [
                    "Strength lifts get 3 sets of 5 at about 70% of your max. For a 300 lb max, that’s 210 lb. Do the planned reps. Your max stays the same.",
                    "Hypertrophy lifts keep the weight and rep estimates from the last hard week. You lose up to 2 sets, so 4 sets become 2 and 3 become 2. One or two sets stay the same. Leave at least 3 good reps on every set.",
                ]
            ),
            Entry(
                question: "What happens if something hurts?",
                answer: [
                    "Stop right away if you feel pain. If it’s severe or doesn’t go away, see a health professional.",
                    "Stopping early? Tap •••, then Skip Exercise. The app asks for a pain rating only if you’ve logged at least one working set. Warmups alone don’t count.",
                    .figure(.pain),
                    "A lighter week still happens on schedule. If you rate a hypertrophy lift Severe or Extreme in the last regular week, the check-in comes after the lighter week.",
                ]
            ),
            Entry(
                question: "What if I miss workouts or take a break?",
                answer: [
                    "A day off leaves your next workout in place. Skipping a workout moves the program forward. Even after a long break, you can pick up where you left off.",
                    .figure(.breaks),
                ]
            ),
            Entry(
                question: "Should I adjust my weights after a break?",
                answer: [
                    "Start with the weights in your plan. After 3 weeks without a workout, PowerJack asks if the next sets should get lighter when your first set falls short. Choosing No turns this off until you turn it back on in Settings.",
                    .screenshot(.init(image: "FAQ/return-weights", description: "Yes and No when PowerJack offers to adjust your weights after a break.")),
                    "Your first set stays as planned. If you miss its target by 2 reps or more, the sets after it get lighter to match what you did. If you get closer than that, nothing changes. For example, 5 reps at 185 lb with a target of 8 makes the next sets 170 lb.",
                    "It also works for a single exercise. If you keep training but go 3 weeks without a working set of one exercise, its first set back decides the rest. You keep the planned sets and reps, and you can always type a different weight.",
                ]
            ),
            Entry(
                question: "What if I keep missing my target on one lift?",
                answer: [
                    "PowerJack multiplies weight by reps for each working set and adds them up. If you finish below 90% of the original plan two weeks in a row, it checks the weight for that lift on that day. The weight can stay the same or go down.",
                    "For example, if your target is 3,000 lb, 2,700 lb is enough. Warmups don’t count. Extra working sets count toward the same target. To add one, tap +/− beside Working Sets and choose Add Set.",
                    .screenshot(.init(image: "FAQ/add-set", description: "Add Set in the Working Sets menu.")),
                    "Missing the target twice on Day 2 doesn’t put a limit on Day 1. Skipping the day or taking a scheduled lighter week breaks the streak.",
                ]
            ),
        ]),
        Topic(title: "Getting the Most Out of It", entries: [
            Entry(
                question: "How often should I train?",
                answer: [
                    "Pick a schedule you can repeat most weeks. If you usually have three free days, start with a three-day template.",
                    "You can choose a different schedule for your next program.",
                ]
            ),
            Entry(
                question: "How hard should I push?",
                answer: [
                    "For hypertrophy, stop when you have about 2 good reps left, even if that means doing fewer or more reps than the estimate. In a lighter week, leave at least 3.",
                    "“Next” under Working Sets marks a strength lift. Do the planned reps with good form, then rate how many more you could have done. In PowerJack programs, follow the rule for each lift. A one-time substitute hides “Next” but keeps the original lift’s rule.",
                ]
            ),
            Entry(
                question: "How do I get my ratings right?",
                answer: [
                    "Log only the reps you did on each set. Rate the exercise once, based on your last working set. How many more reps could you have done with good form?",
                    "If the next rep would have needed a swing or a bounce, you had 0 good reps left.",
                    "If you aimed for 2 left but had 1, choose 1.",
                ]
            ),
            Entry(
                question: "Should I skip the lighter weeks?",
                answer: [
                    "Keep the lighter week in your plan. It gives you a break before the next block. Your strength max stays the same, and your hypertrophy lifts pick up from the last hard week.",
                ]
            ),
            Entry(
                question: "Can I change the plan?",
                answer: [
                    "Yes. Use One-Time Substitute to swap an exercise for today. To change rest times, edit the exercise.",
                    "When you change the weight or reps during a workout, log what you actually did. PowerJack uses what you log to plan future workouts.",
                ]
            ),
            Entry(
                question: "What about food and sleep?",
                answer: [
                    "Make time for sleep and include protein in your meals. In studies of adults who lifted weights, gains in lean body mass leveled off at about 1.6 g of protein per kg of body weight per day (0.7 g per lb).",
                ],
                sources: [
                    Source(
                        title: "Morton 2018: protein and muscle gains",
                        url: URL(string: "https://doi.org/10.1136/bjsports-2017-097608")!
                    ),
                ]
            ),
        ]),
        // Topics below explain each button, menu and setting, one entry each.
        // Developers: keep docs/faq/faq-code-map.json in step (see scripts/faq/faq_check.py).
        Topic(title: "During a Workout", entries: [
            Entry(
                question: "Can I swap an exercise just for today?",
                answer: [
                    "Yes. Before you log the first working set, open the ••• menu and tap One-Time Substitute. Pick the exercise you want to do today.",
                    .screenshot(.init(image: "FAQ/one-time-substitute", description: "One-Time Substitute in the workout menu.")),
                    "The substitute keeps the original lift's plan. For strength, “Next” disappears, but you still do the number shown in Reps. For hypertrophy, use Reps as a guide and stop with about 2 good reps left, or at least 3 in a lighter week.",
                    "PowerJack looks up weights for the substitute. If Weight is blank, enter the weight you use.",
                    "You can tap Undo Substitute until you log a working set. Next week the original exercise returns automatically.",
                ]
            ),
            Entry(
                question: "Can I pause a workout?",
                answer: [
                    "Yes. Go back to your program, open the ••• menu and tap Pause Workout. Paused time doesn't count toward your workout.",
                    .screenshot(.init(image: "FAQ/pause-workout", description: "Pause Workout in the program menu.")),
                    "Choose Resume Workout in the same menu. Rest alerts stop while paused. A rest that ended during the pause won't restart.",
                ]
            ),
            Entry(
                question: "Can I add or remove a set?",
                answer: [
                    "Yes. Tap +/− beside Working Sets, then Add Set or Remove Last Set. Beside Warmup, choose Add Warmup Set or Remove Warmup Set.",
                    .screenshot(.init(image: "FAQ/add-set", description: "Add Set in the Working Sets menu.")),
                    "You can only remove the last set before you log it. Keep at least one working set. Removing the last warmup turns warmups off.",
                ]
            ),
            Entry(
                question: "Can I skip my warmups?",
                answer: [
                    "Yes. Tap +/− beside Warmup. Choose Skip Warmups for today or Turn Off Warmups for this exercise on this day every week.",
                    .screenshot(.init(image: "FAQ/skip-warmups", description: "Skip Warmups in the Warmup menu.")),
                    "To bring back warmups you turned off, open the ••• menu and tap Turn On Warmups.",
                ]
            ),
            Entry(
                question: "Can I leave a note on an exercise?",
                answer: [
                    "Yes. Open the ••• menu, tap Add Note, type a reminder like “Seat height 4” and tap Save.",
                    .screenshot(.init(image: "FAQ/add-note", description: "Add Note in the workout menu.")),
                    "The note appears on that exercise on the same program day each week. Choose Edit Note to change or delete it. One-time substitutes don't show notes.",
                ]
            ),
            Entry(
                question: "Can I change an exercise's rep range or rest?",
                answer: [
                    "Yes. Open the ••• menu and tap Edit Exercise. Change the rep range, fatigue level or rest time, then tap Save.",
                    .screenshot(.init(image: "FAQ/edit-exercise", description: "Edit Exercise in the workout menu.")),
                    "Your changes apply wherever you use that exercise. For built-in exercises, the name, equipment, muscles and choice of reps or time are fixed.",
                ]
            ),
            Entry(
                question: "Can I superset during a workout?",
                answer: [
                    "Yes. Open an exercise's ••• menu and tap Add to Superset. Pick another exercise or an existing group. Do one set of each exercise in turn, then rest before the next round.",
                    .screenshot(.init(image: "FAQ/add-to-superset", description: "Add to Superset in the workout menu.")),
                    "Choose Edit Superset in the same menu to change the order or remove an exercise from the group.",
                ]
            ),
            Entry(
                question: "Can I fix a workout I already finished?",
                answer: [
                    "Yes. Under Progress in your program, tap the finished day and choose Open Workout. In the ••• menu, tap Unlock completed workout.",
                    .screenshot(.init(image: "FAQ/unlock-workout", description: "Unlock completed workout in the finished workout menu.")),
                    "Correct the weight or reps, then choose Lock workout in the same menu. Closing PowerJack also locks it.",
                ]
            ),
            Entry(
                question: "Where can I see my best lifts for an exercise?",
                answer: [
                    "For an exercise that tracks weight and reps, tap its name at the top of the workout. Under Best by Reps, you'll see your best weights for each rep count from the last 180 days. “Est.” marks an estimate.",
                    .screenshot(.init(image: "FAQ/rep-maxes", description: "The exercise name at the top of the workout.")),
                    "Your 1 Rep Max is the most you could lift once. Tap Edit to change it or Set Your Max to enter your first estimate.",
                ]
            ),
            Entry(
                question: "What if I don't know my max?",
                answer: [
                    "Your max is the most weight you can lift once with good form. When PowerJack asks you to confirm it, tap I Don't Know, then Work Up by Feel.",
                    .screenshot(.init(image: "FAQ/confirm-max", description: "Work Up by Feel after tapping I Don't Know.")),
                    "Before the listed working sets, start light and do sets of 5. Add a little weight each set until you could do just one more good rep after the fifth. Then use that weight for all three working sets of 5.",
                ]
            ),
            Entry(
                question: "How long will my workout take?",
                answer: [
                    "Look under Up next in your program for the estimated time. During a workout, In progress shows how much time is left.",
                    .screenshot(.init(image: "FAQ/workout-length", description: "About 40 min remaining on the In progress card.")),
                    "The estimate includes sets, rests and a minute of setup per exercise or superset. It uses your logged sets to learn your pace.",
                ]
            ),
            Entry(
                question: "How do timed exercises like planks work?",
                answer: [
                    "When adding or editing your own exercise, choose Time under Count and tap Save. In the workout's Time field, enter 45 for 45 seconds or 130 for 1 minute 30 seconds.",
                    .screenshot(.init(image: "FAQ/timed-exercise", description: "The Count picker in Edit Exercise. Tap Time for a timed hold.")),
                    "In your workout, check the time and any required weight, then tap play. After a three-second countdown, hold until the timer reaches zero. PowerJack logs the set automatically.",
                    "Tap the square to stop early. PowerJack rounds down to the last full 5 seconds. A hold of 18 seconds logs 15 seconds. A hold under 5 seconds logs nothing.",
                    "For Time Left, report how much longer you could have held your last set with good form. Choose 0:10 if you held for 30 seconds and could have reached 40.",
                ]
            ),
            Entry(
                question: "What's a run step in a workout?",
                answer: [
                    "A run step adds a run to your workout. It uses a separate app called Wind Run. Without that app, open the ••• menu and choose Skip Exercise.",
                    "With Wind Run installed, finishing the exercise before the run opens the app. When you swipe to the run yourself, tap Open Wind Run. Run on your iPhone or Apple Watch, then save the run to send your time and distance back to PowerJack.",
                ]
            ),
        ]),
        Topic(title: "Programs", entries: [
            Entry(
                question: "What if I'm traveling?",
                answer: [
                    "Open your program's ••• menu and tap Travel Mode. This pauses your regular program. Starting Travel Mode during a workout skips the remaining sets.",
                    .screenshot(.init(image: "FAQ/travel-mode", description: "Travel Mode in the program menu.")),
                    "Choose the day you'll train at home again. Partway through a week, you can choose to finish that week when you return or skip the rest of it.",
                    "Take a break or choose a short travel plan. For a plan, pick your equipment, workout length and days per week.",
                    "To change your return date or end the trip early, open the same menu and tap Edit Travel.",
                ]
            ),
            Entry(
                question: "Can I change the exercises in a program I've started?",
                answer: [
                    "Yes. Open your program's ••• menu and tap Edit Days. Add, remove, replace or reorder exercises. Changes save automatically and leave your template alone.",
                    .screenshot(.init(image: "FAQ/edit-days", description: "Edit Days in the program menu.")),
                    "Changes apply right away to the workout in progress and days you haven't started. Logged sets stay put. For days you've finished, changes start next week.",
                ]
            ),
            Entry(
                question: "How do I swap two days?",
                answer: [
                    "Open a day in your template or in your program's Edit Days. Tap Swap Day (the two arrows at the top) and choose the other day. The two workouts trade places.",
                    "Swap the same days again to undo it. In an active program, neither day can have sets logged this week.",
                ]
            ),
            Entry(
                question: "Can I do a later day's workout early?",
                answer: [
                    "Yes. Before starting a workout, tap a later day this week under Progress, then tap Do Workout Now. This option is unavailable during a workout or on a trip.",
                    "Just This Week trades that workout with the next one for this week only. For example, do Friday's workout on Monday and Monday's on Friday. Next week the usual order returns.",
                    "Swap Days for Good keeps the new order for the rest of the program. Either way, each workout builds on its own past sets.",
                ]
            ),
        ]),
        Topic(title: "Templates and Exercises", entries: [
            Entry(
                question: "Can PowerJack build a template for me?",
                answer: [
                    "Yes. In Templates, tap + and choose Build for Me. Pick 2 to 6 days a week and a session length. Choose which muscles and exercises to focus on and whether to pair exercises in supersets.",
                    .screenshot(.init(image: "FAQ/build-for-me", description: "The Templates + menu, with Build for Me circled.")),
                    "Tap equipment to turn it on or off. These choices also change My Gym. With Apple Intelligence available, try typing “no overhead pressing” in the Anything Else? field.",
                    "Tap Build, review the exercises and make any changes. Tap Save Template to keep it. Already planned some days? Use Fill the Rest to build just the empty days.",
                ]
            ),
            Entry(
                question: "Can I use resistance bands?",
                answer: [
                    "Yes. Go to Settings > My Gym > Equipment > Bands. Tap Add Band for each band you use. Drag them into order, lightest at the top. Your plan treats the next band down as a heavier weight.",
                    .screenshot(.init(image: "FAQ/bands", description: "The Bands equipment page, with the band list circled.")),
                    "Swipe left on a band you've used and tap Hide to leave it out of future plans. Past sets still show that band.",
                    "In a workout, pick your band from the menu where you'd usually enter a weight.",
                ]
            ),
            Entry(
                question: "What is an exercise's fatigue level?",
                answer: [
                    "Fatigue Level tells PowerJack how tiring a lift is. It sets your usual rest between sets. Low gives you a short rest, Moderate a standard rest and High a long rest.",
                    .screenshot(.init(image: "FAQ/fatigue-level", description: "The exercise form, with Fatigue Level circled.")),
                    "Edit the exercise to change Fatigue Level. To set an exact time, tap Rest Between Sets. That time takes priority.",
                ]
            ),
            Entry(
                question: "What is Moves Like?",
                answer: [
                    "Moves Like tells PowerJack which built-in exercises use the same movements as your custom exercise. This helps it find similar lifts in search and suggest replacements.",
                    .screenshot(.init(image: "FAQ/moves-like", description: "Advanced Data, with Moves Like circled.")),
                    "PowerJack looks for matches by name. To choose your own, open Advanced Data > Moves Like and pick up to three exercises. You can also set how each joint moves in Advanced Data.",
                ]
            ),
        ]),
        Topic(title: "Charts", entries: [
            Entry(
                question: "How do I find the workouts I logged on a day?",
                answer: [
                    "In Data, tap This week. Use the arrows to change months. A check marks one workout. A number means you logged more than one. Tap a date, then tap a workout below the calendar to see its sets.",
                    .screenshot(.init(image: "FAQ/workout-calendar", description: "Workout history, with a logged day circled and its workout below.")),
                    "Goal shows how many workouts your program calls for each week. Without a program, Usually shows your weekly average, rounded to a whole workout. It uses up to 52 full weeks since you started logging. Weeks off count, and recent weeks count more. Until you have a full week of history, you'll see just the workout count.",
                ]
            ),
            Entry(
                question: "How do I change a chart's dates?",
                answer: [
                    "Tap a range at the top of the chart. Each one ends today. Choose 1W for 7 days, 1M for one month, 3M for three months, YTD for everything since January 1 or All for your entire history.",
                    .screenshot(.init(image: "FAQ/chart-range", description: "A chart page, with the range bar circled.")),
                ]
            ),
            Entry(
                question: "Can I change how a chart looks?",
                answer: [
                    "Yes. Tap the sliders at the top right. Choose a chart type and dates. Use Focus to narrow the chart to specific muscles or exercises where available. Tap Apply.",
                    .screenshot(.init(image: "FAQ/customize-chart", description: "A chart page, with the sliders button circled.")),
                    "To start over, tap Restore chart defaults, then Apply.",
                ]
            ),
            Entry(
                question: "Can I keep the view a search gives me?",
                answer: [
                    "Yes. Open a standard chart from search. Tap the pin to make this view the default for that chart in Data. Tap the star to keep a separate copy in Favorites.",
                    .screenshot(.init(image: "FAQ/default-view", description: "A chart opened from search, with the pin circled.")),
                    "To reset the default, clear your search and open the original chart in Data outside Favorites. Tap the sliders, then Restore chart defaults and Apply.",
                ]
            ),
            Entry(
                question: "How do I graph a question in Data?",
                answer: [
                    "Type what you want to measure and how to group it. Try “bench reps by week” or “sets by exercise”. For “bench weight vs reps”, each dot shows a weight and rep count you logged together.",
                    .screenshot(.init(image: "FAQ/search-interpretation", description: "A search graph with its interpretation controls.")),
                    "Use the custom graph for the exact dates, weight or rep count you asked for. Standard charts use their own date ranges and can include other sets. Tap Open in Custom Graph to change or save the graph.",
                ]
            ),
            Entry(
                question: "How do I change what a search graph measures?",
                answer: [
                    "Tap Edit interpretation beside the custom graph heading. Under Measure, try switching from Total Sets to Weight Moved. It adds up weight × reps for completed working sets. Use Include to pick exercises or muscles. You can also change the dates and how results are grouped.",
                    .screenshot(.init(image: "FAQ/search-interpretation", description: "The controls for changing a search graph, with Measure circled.")),
                    "Your changes affect only the custom graphs in this search. Tap Reset to search to undo them. To keep a graph, tap Open in Custom Graph and save it.",
                ]
            ),
            Entry(
                question: "How do I graph sets at an exact weight or rep count?",
                answer: [
                    "Try “Which exercise had the most reps at 135 lb?” to compare the best single set for each exercise at that weight. You can also search for a rep count. When you include both numbers, they must match the same set.",
                    .screenshot(.init(image: "FAQ/search-exact-sets", description: "An exact-weight search with the weight filter circled.")),
                    "Tap Edit interpretation, then Include to change the weight or rep count. Tap Plotted values to see the numbers.",
                ]
            ),
            Entry(
                question: "Why does one search show several custom graphs?",
                answer: [
                    "Each graph answers a different part of your question. Try “Training overview last month” to see when you trained and how your work split across muscles or exercises.",
                    .screenshot(.init(image: "FAQ/search-story", description: "The training breakdown with the muscle selector circled.")),
                    "Tap Explore and choose a muscle to see which exercises worked it. PowerJack shows only the breakdowns your log supports. You can open and save each graph separately.",
                ]
            ),
            Entry(
                question: "How do I see the numbers behind a search graph?",
                answer: [
                    "Tap Plotted values below the graph. Each row shows the value of a point or bar in your units. For workout comparisons, it also shows the date.",
                    .screenshot(.init(image: "FAQ/search-graph-values", description: "A search graph with Plotted values circled.")),
                    "When the graph compares several exercises or muscles, use Series to see one at a time. Tap Done to return to the graph.",
                ]
            ),
            Entry(
                question: "What is Custom Graph?",
                answer: [
                    "Custom Graph lets you build your own chart in Data. Use Show to pick what to measure and By to choose what goes along the bottom. For example, choose Most Reps in a Set by Date to track your best sets.",
                    .screenshot(.init(image: "FAQ/custom-graph", description: "The Custom Graph page, with its choices circled.")),
                    "Use Interval to group dates by day, week or month. Tap Filter to pick exercises, muscles, an exact weight or a rep count. Color by splits the results into groups.",
                    "The available chart types depend on your choices. A scatter plot pairs two numbers from the same set or workout. A pie shows shares of a total. Tap Plotted values to see the numbers.",
                    "To keep the graph, tap the bookmark, name it and tap Save. Later changes save automatically. Tap the star to add it to Favorites. Open Custom Graph again to start a new one.",
                ]
            ),
            Entry(
                question: "How do the pie charts work?",
                answer: [
                    "Tap a slice or its row to see its share in the center. Tap empty space to clear the selection.",
                    .screenshot(.init(image: "FAQ/pie", description: "A pie chart, with one slice picked and circled.")),
                    "In Weight Moved, tap a muscle twice to see its exercises. Tap an exercise to highlight it in the chart above. That chart adds up the weight you moved over the selected dates.",
                    "Drag the ring to select the slice at the top. Flick to spin it and touch it to stop. Tap the expand button for a full-screen view.",
                ]
            ),
            Entry(
                question: "What do the charts show?",
                answer: [
                    "Exercises lists lifts with an estimated one-rep max, most trained first. Tap a lift to see your progress, records and best sets.",
                    "Set Volume shows weekly working sets by muscle. Each set counts as one for the main muscle and half for each muscle that helps.",
                    "Reps by Muscle shows each muscle's share of your reps and the rep ranges you used. Workout Time shows how often and how long you trained.",
                    .screenshot(.init(image: "FAQ/chart-gallery", description: "The Data tab's chart tiles, circled.")),
                    "Weight Moved adds up weight × reps for completed working sets. A bench press with two 20\u{00A0}lb dumbbells for 10 reps counts as 400\u{00A0}lb. Tap Weight Moved near the top of Data to see the total by muscle.",
                    "Tap the new records count to see records from the last 30 days that still stand.",
                ]
            ),
            Entry(
                question: "How do timed holds earn records?",
                answer: [
                    "Beat your previous time at the same weight or hold more weight for the same time. Your first workout sets the mark to beat. For example, after a 30-second plank, a 40-second plank in a later workout earns a record.",
                    .screenshot(.init(image: "FAQ/hold-records", description: "The Records list with a timed hold and its added weight circled.")),
                    "PowerJack compares each hold with your full history. Holds with bands don't count. In Data, tap the new records count to see recent records, then tap a record to open the exercise.",
                ]
            ),
            Entry(
                question: "Can I remove a recent search?",
                answer: [
                    "Yes. In Recents, tap ••• beside the search or touch and hold it. Choose Remove from Recents.",
                    .screenshot(.init(image: "FAQ/remove-recent", description: "A recent search, with its ••• button circled.")),
                ]
            ),
        ]),
        Topic(title: "Settings", entries: [
            Entry(
                question: "How do I find a setting?",
                answer: [
                    "Tap Search Settings and FAQ at the top of Settings. Try “kg” for weight units or “vibrate” for buzz alerts. Matching settings appear first, followed by FAQ questions.",
                    .screenshot(.init(image: "FAQ/settings-search", description: "Settings, with the search field circled.")),
                ]
            ),
            Entry(
                question: "Why do the bars fade during a workout?",
                answer: [
                    "Fade Controls When Idle hides the top buttons and exercise strip after 3 seconds. Tap an empty spot to bring them back. Editing or checking off a set won't bring them back.",
                    "This setting is off by default. Change it in Settings > Appearance. The controls stay visible with VoiceOver on.",
                    .screenshot(.init(image: "FAQ/fade-controls", description: "Settings, Appearance, with Fade Controls When Idle circled.")),
                ]
            ),
            Entry(
                question: "Can I keep my screen on during a workout?",
                answer: [
                    "Yes. Turn on Keep Screen On in Settings > Appearance. Your iPhone stays awake while PowerJack is open and your workout is running. Pausing or finishing the workout lets your screen lock as usual.",
                    .screenshot(.init(image: "FAQ/keep-screen-on", description: "Settings, Appearance, with Keep Screen On circled.")),
                ]
            ),
            Entry(
                question: "Can I use kg instead of lb?",
                answer: [
                    "Yes. Go to Settings > My Gym > Weight Unit and choose Kilograms. Enter new weights in kg. PowerJack also shows your old weights in kg without changing what you logged.",
                    .screenshot(.init(image: "FAQ/weight-unit", description: "Settings, My Gym, with Weight Unit circled.")),
                ]
            ),
            Entry(
                question: "How do I turn weight adjustments after breaks back on?",
                answer: [
                    "Go to Settings > Personalization and turn on Adjust After Breaks. This also brings back the question you see when you start a workout after 3 weeks away. PowerJack still checks for missed targets when this setting is off.",
                    .screenshot(.init(image: "FAQ/adjust-after-breaks", description: "Adjust After Breaks in Personalization settings.")),
                ]
            ),
            Entry(
                question: "What is Lifting Level?",
                answer: [
                    "It tells PowerJack how long you've been lifting. In Settings > Personalization, choose Beginner for less than a year, Intermediate for at least 1 but under 3 years, or Advanced for 3 years or more.",
                    .screenshot(.init(image: "FAQ/lifting-level", description: "Settings, Personalization, with Lifting Level circled.")),
                    "Your level limits how much your estimated maximum weight can rise per strength workout. The limit is 3% for Beginner, 2% for Intermediate and 1% for Advanced.",
                    "Your choice takes priority. Until you choose, PowerJack counts from your earliest logged or imported lift, including strength workouts you let it read from Apple Health. With no history or less than a year on record, it uses Intermediate.",
                ]
            ),
            Entry(
                question: "Where does the rest timer show?",
                answer: [
                    "In Settings > Personalization, turn on In-App Timer for a countdown at the top of PowerJack.",
                    "Turn on Dynamic Island & Lock Screen to see the countdown outside the app. Tap it to return to your exercise.",
                    .screenshot(.init(image: "FAQ/rest-timer-settings", description: "Settings, Personalization, with In-App Timer and Dynamic Island & Lock Screen circled.")),
                ]
            ),
            Entry(
                question: "Can my iPhone or Apple Watch buzz when rest ends?",
                answer: [
                    "Yes. In Settings > Personalization > Haptics, choose iPhone, Apple Watch or both under Buzz On.",
                    .screenshot(.init(image: "FAQ/haptics", description: "Settings, Haptics, with Buzz On circled.")),
                    "Time to Lift sets the buzz pattern for the end of your rest. Turn on Heads-Up for an earlier buzz and choose how early it comes.",
                    "Your iPhone buzzes only while PowerJack is on screen. With the phone locked, Voice can still announce your next set.",
                    "Allow notifications on your watch. It plays the pattern with PowerJack on screen and taps once per alert with your wrist down.",
                ]
            ),
            Entry(
                question: "Can PowerJack say my next set out loud?",
                answer: [
                    "Yes. Turn on Voice in Settings > Personalization. PowerJack announces your next set when your rest ends, even with your iPhone locked.",
                    .screenshot(.init(image: "FAQ/voice", description: "Settings, Personalization, with Voice circled.")),
                ]
            ),
            Entry(
                question: "How do I turn off hints?",
                answer: [
                    "Go to Settings > Personalization and turn off Hints. This hides the tips that appear during your first workouts.",
                    .screenshot(.init(image: "FAQ/hints", description: "Settings, Personalization, with Hints circled.")),
                ]
            ),
            Entry(
                question: "What does iCloud Backup keep?",
                answer: [
                    "It keeps a private copy of your programs, templates and workout history in iCloud.",
                    .screenshot(.init(image: "FAQ/icloud-backup", description: "Settings, Your Data, with iCloud Backup circled.")),
                    "On a new iPhone or after reinstalling, sign in to iCloud with the same Apple Account. Open PowerJack and leave iCloud Backup on in Settings > Your Data. Your saved data syncs automatically.",
                    "Backup is on by default. Turning it off deletes the backup and keeps your workouts on this iPhone. Your paired Apple Watch can still sync directly with your iPhone.",
                ]
            ),
            Entry(
                question: "Can my workouts go to Apple Health?",
                answer: [
                    "Yes. In Settings > Your Data, leave Save to Apple Health on and allow PowerJack to save workouts when asked. If you already said no, change PowerJack's permissions in the Health app.",
                    .screenshot(.init(image: "FAQ/apple-health", description: "Settings, Your Data, with Save to Apple Health circled.")),
                    "Finished workouts appear in Fitness as strength training. Health gets the workout time and any heart rate and calorie data collected with your permission. Your sets and weights stay in PowerJack.",
                ]
            ),
            Entry(
                question: "How do I archive, restore, or delete a program?",
                answer: [
                    "Stop the program first if it's active. In Programs, swipe left on it and tap Archive or Delete. Archive hides the program but keeps its workouts in Data.",
                    "To bring it back, open Settings > Your Data > Archived Programs. Select one or more programs and tap Restore above the list.",
                    .screenshot(.init(image: "FAQ/archived-programs", description: "Archived Programs with the selection and actions circled.")),
                    "“History only” means an older version kept the workouts after you deleted the program. You can delete that history. Deselect those entries to use Restore.",
                    "Delete permanently removes the selected programs and their workouts from PowerJack, including synced copies. Manage workouts saved to Apple Health separately in Health.",
                ]
            ),
            Entry(
                question: "Can I export my workout history?",
                answer: [
                    "Yes. In Settings > Your Data, tap Export Workout History, then Export. Choose where to save or send the CSV file. You can open it in a spreadsheet.",
                    .screenshot(.init(image: "FAQ/export-history", description: "Settings, Your Data, with Export Workout History circled.")),
                    "The file lists sets from your PowerJack programs, including archived ones. Check Set Status to see which sets you completed. Sets imported from other apps aren't included.",
                    "Anyone with the file can read your history, including pain ratings.",
                ]
            ),
            Entry(
                question: "Where's the privacy policy?",
                answer: [
                    "Open Settings > Legal > Privacy Policy. Legal also has the Terms and Conditions. To check your app version, scroll to the bottom of Settings.",
                    .screenshot(.init(image: "FAQ/legal", description: "Settings, with Legal circled.")),
                ]
            ),
        ]),
    ]
}
