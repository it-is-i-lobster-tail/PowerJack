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
                    "A lifting app that plans your training and moves it forward for you.",
                    "You pick a program, lift, and tell PowerJack how each exercise felt. It uses that to set up next week, so your plan keeps pace with you instead of staying the same.",
                ]
            ),
            Entry(
                question: "Why was PowerJack made?",
                answer: [
                    "Most lifting apps are either a notebook or a fixed plan. A notebook records what you did and leaves the thinking to you. A fixed plan tells you what to do, but doesn't change when a week goes badly, or when you're ready for more.",
                    "PowerJack was made to sit in between, like a coach in your pocket. Your workout is ready when you open the app, it adjusts to how your training is really going, and it stays out of the way while you lift.",
                    "It's also private by design: no accounts, no ads and no tracking. And its code is public, so anyone can see exactly how it works.",
                ]
            ),
            Entry(
                question: "Where does the name come from?",
                answer: [
                    "Getting \"jacked\" means building bigger muscles. The scientific word for it is hypertrophy. Powerlifting is about getting as strong as you can, especially at the squat, bench press and deadlift.",
                    "Training for size and training for strength overlap, but each works best when it's planned for. Wanting both, bigger and stronger, is PowerJacking.",
                    "That's where the name comes from, and why there are three kinds of programs: Hypertrophy, Strength and PowerJack.",
                ]
            ),
            Entry(
                question: "Who is PowerJack for?",
                answer: [
                    "Adults who already know how to do their lifts with good form. PowerJack plans your training, but it doesn't teach technique. If you're brand new to lifting, learn the basics with a coach first.",
                    "Beyond that, it works whether this is your first real program or you've been lifting for years. Your plan starts from what you can do today.",
                ]
            ),
            Entry(
                question: "Is it based on research?",
                answer: [
                    "Yes. How PowerJack plans, from how close to your limit each set ends to how many sets each muscle gets, how long you rest and when you take a lighter week, follows published research on building muscle and strength.",
                    "You don't need to know any of it to use the app. These are some of the main studies behind it.",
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
                    "Yes. There's no account to make, and no ads, analytics or tracking. Everything you log stays on your iPhone.",
                    "If you turn on iCloud Backup in Settings, a copy is kept in your own private iCloud, so a new iPhone or a reinstall picks up where you left off. Only you can see it, and turning it off deletes that copy.",
                ]
            ),
        ]),
        Topic(title: "Using PowerJack", entries: [
            Entry(
                question: "How do I get started?",
                answer: [
                    "1. Open Templates and choose a kind of program at the top: Hypertrophy, Strength or PowerJack.",
                    "2. Pick a template. Each one shows how many days a week it trains. Tap it to see its workouts, and change anything you like.",
                    "3. Open Programs, tap +, choose your template and how many weeks to run it, then tap Start Program.",
                    "4. Tap Start Workout. Your first week sets your starting point.",
                    "Choose a template with the number of days you can train every week, not the most you could manage in a good week.",
                ]
            ),
            Entry(
                question: "Which kind of program should I choose?",
                answer: [
                    "Hypertrophy, if building muscle is your main goal. Most sets use moderate weights for more reps, taken close to your limit.",
                    "Strength, if you want to lift as much as you can on big lifts like the squat, bench press and deadlift. Those lifts stay heavy, for fewer reps.",
                    "PowerJack, if you want both. Your main lifts start with one heavy set, then lighter sets for more reps, and the rest of the workout builds muscle.",
                    "Each one builds some muscle and some strength. You can choose a different kind for your next program.",
                ]
            ),
            Entry(
                question: "What's the difference between a template and a program?",
                answer: [
                    "A template is your training week on paper: which days you train, and which exercises you do on each.",
                    "A program is a template in action, for the number of weeks you choose. It keeps track of what you lift and plans each week from the one before.",
                    "Editing a template doesn't change programs you've already started from it. You run one program at a time, so starting a new one stops the current one.",
                ]
            ),
            Entry(
                question: "Can I build my own template?",
                answer: [
                    "Yes. In Templates, tap + and give it a name, how many days a week you'll train, and up to four focus muscles: the ones you most want to grow. Hypertrophy and PowerJack programs give focus muscles extra sets.",
                    "Then build each day by adding exercises. Swipe an exercise either way for Superset, Edit, Change and Trash. Change swaps in another exercise in the same spot. The first Superset starts superset A, and later ones add to it or start the next one. You do one set of each in turn and then rest. Swipe a superset to unstack it. Tap a superset to change its order, or to take out or change one exercise. Touch and hold to move an exercise or a whole superset. You can also copy a whole day to another day.",
                    "Everything saves as you go.",
                ]
            ),
            Entry(
                question: "What happens during a workout?",
                answer: [
                    "Every set is filled in with its target weight and reps, and each exercise shows its aim: how many reps to leave in the tank.",
                    "Warmup sets come first and don't count toward your progress. For each working set, tap the circle when you're done. If you lifted a different weight or did different reps, change the numbers first, so next week is planned from what really happened.",
                    "A rest timer counts down between sets. It can show in the Dynamic Island and on your Lock Screen too.",
                    "To keep your iPhone lit during a workout, turn on Keep Screen On in Settings, Appearance. It stays on until you pause, finish, or leave PowerJack. Apple Watch can't stay lit: it dims when you lower your wrist and shows your workout again when you raise it.",
                    "After an exercise's last set, rate it: how many more good reps you could have done, and whether anything hurt. It takes a few seconds, and it's what your next week is planned from.",
                    "After the last exercise, you'll see the whole workout. Tap any exercise to go back to it, or tap Finish Workout to see your summary.",
                ]
            ),
            Entry(
                question: "What if I can't do an exercise today?",
                answer: [
                    "Use the ••• menu. Change Exercise swaps it for another one for the rest of the program, with weights set for the new exercise. Your template stays as it was.",
                    "Skip Exercise skips what's left of it today, and Skip Workout skips the whole day. Skipped work isn't made up later. Your plan simply carries on.",
                    "Skipped an exercise by mistake? Choose Restore Exercise in the same menu before you finish the workout. Skipped a workout? Tap its day in Progress to restore it, as long as its week isn't over.",
                ]
            ),
            Entry(
                question: "How do rest times work?",
                answer: [
                    "Each exercise has a fatigue level. More tiring exercises, like squats, get longer rests. Set how long each rest is in Settings > Personalization > Rest Between Sets, or give one exercise its own rest time by editing it.",
                    "Strength and PowerJack programs give your heaviest lifts longer rests of their own.",
                ]
            ),
            Entry(
                question: "Can I share a template or an exercise?",
                answer: [
                    "Yes. Tap Share on a template, or on an exercise you made, and send it with AirDrop, Messages, Mail or Files. A template brings every exercise it uses along with it.",
                    "When someone opens the file, PowerJack shows what's in it before anything is added. If they already have an exercise with the same name but set up differently, they can use theirs or keep both.",
                ]
            ),
            Entry(
                question: "Can PowerJack remind me to lift?",
                answer: [
                    "Yes. Turn on Preview Reminders in Settings > Personalization. Once PowerJack learns when you usually lift, it sends a preview of your next workout a few hours before. Tap it to see the workout.",
                    "If you usually lift before 9 a.m., the preview comes the evening before instead, at the Evening Reminder time you pick.",
                ]
            ),
            Entry(
                question: "Does it work on Apple Watch?",
                answer: [
                    "Yes. With iCloud Backup turned on, you can start or resume a workout, log sets, rate exercises and finish from your watch. Start the program itself on your iPhone.",
                ]
            ),
            Entry(
                question: "What can I change in Settings?",
                answer: [
                    "Appearance picks light or dark. My Gym has lb or kg, your equipment and the exercises you've added. Personalization has the rest timer, how long you rest, workout reminders and hints. Your Data has iCloud Backup, exporting your history and importing it from another app.",
                ]
            ),
        ]),
        Topic(title: "Exercises and Equipment", entries: [
            Entry(
                question: "How do I find an exercise?",
                answer: [
                    "Search by name, muscle or equipment, like \"incline db press\" or \"rear delts\". Typos and gym shorthand are fine.",
                    "On iPhones with Apple Intelligence, longer searches work too. Type something like \"shoulders, no bench\" and tap Search.",
                ]
            ),
            Entry(
                question: "Can I add my own exercise?",
                answer: [
                    "Yes. When you add an exercise, type its name and tap Add below the results, or tap +. Give it its muscles and equipment.",
                    "PowerJack fills in what it moves like from the name, so it shows up next to similar lifts in search, Change and your charts. To set it yourself, open Advanced Data and pick up to three lifts it moves like, or set its joints by hand.",
                    "All the exercises you've added or imported are in Settings > My Gym > My Custom Exercises.",
                ]
            ),
            Entry(
                question: "Can I delete an exercise I made?",
                answer: [
                    "Yes. Open it and tap the trash button. If you've never used it, it's deleted.",
                    "If it has logged sets or is in a template or program, you can archive it or merge it. Archive hides it from search and keeps its history. Find it again in Settings > My Gym > Archived Exercises, and swipe to unarchive it. Merge moves all its sets into another exercise, so its history carries on there.",
                    "Built-in exercises can't be deleted.",
                ]
            ),
            Entry(
                question: "How does equipment work?",
                answer: [
                    "Settings > My Gym > Equipment lists everything, grouped by kind: barbells, dumbbells, machines and more. Some machines have their own names, like the Smith Machine, Hack Squat or Pec Deck, so you can tell them apart in your exercises.",
                    "Add your own equipment with +. To delete one that exercises use, choose another piece of equipment to move them to first. Their logged sets stay with them.",
                ]
            ),
            Entry(
                question: "How does PowerJack pick my weights?",
                answer: [
                    "Tap a piece of equipment in Settings > My Gym > Equipment and choose its Loads.",
                    "Even Steps uses the smallest jump it can make, like 5\u{00A0}lb on a barbell. Only These Weights uses just the weights you list, like the dumbbells or kettlebells you own.",
                    "Your plan only picks weights you can load. If the next weight up is a big jump, your reps come down to match it, then build back up.",
                ]
            ),
        ]),
        Topic(title: "Data and Charts", entries: [
            Entry(
                question: "What does the Data tab show?",
                answer: [
                    "Charts of your training: strength trends, records, sets by muscle, how often you train and more. Tap a chart to open it. Use Dates to pick Last week, Last month, Last 3 months, YTD or All history, and the chart's menu to see it another way or learn how to read it.",
                    "Each graph has its own expand button to see it full screen and share it. Pinch a graph to zoom in on fewer days, and drag sideways to move along time.",
                ]
            ),
            Entry(
                question: "How do I find a chart?",
                answer: [
                    "Search the way you'd ask, like \"bench last 3 months\", \"squat vs deadlift\" or \"rear delt sets\". Tap a quick search under the field, or one of your recent or suggested searches.",
                    "If nothing matches, PowerJack says why and suggests what you might have meant.",
                ]
            ),
            Entry(
                question: "Can I keep my favorite charts?",
                answer: [
                    "Yes. Tap the star on a chart to add it to Favorites at the top of the Data tab. It keeps the dates and view you picked. On a page with several graphs, each graph has its own star.",
                ]
            ),
            Entry(
                question: "Can I bring in my history from another app?",
                answer: [
                    "Yes. Go to Settings > Your Data > Import Data and pick the app. FitNotes is the first one.",
                    "Export a CSV from FitNotes, choose it, and PowerJack suggests a match for each exercise. Confirm it, pick another exercise, make a new one, or skip it. Then import.",
                    "Imported sets show in your charts. Importing the same file again only adds what's new.",
                ]
            ),
            Entry(
                question: "Can I remove imported sets?",
                answer: [
                    "Yes. Settings > Your Data > View Imported Data lists every imported set by day. Search, tap Select, choose the sets you don't want and tap Delete. Importing the file again brings them back.",
                ]
            ),
            Entry(
                question: "What does Clear Local Cache do?",
                answer: [
                    "The Data tab keeps its charts ready on your iPhone so they open fast. Clear Local Cache throws that away and builds the charts again the next time you open Data. Your workouts aren't touched.",
                ]
            ),
        ]),
        Topic(title: "How Progression Works", entries: [
            Entry(
                question: "How does PowerJack plan my next week?",
                answer: [
                    "Every week runs the same loop. You lift and rate each exercise. When the week is done, PowerJack looks at each exercise in turn and decides what comes next.",
                    .figure(.weeklyLoop),
                    "Each kind of program takes its steps a little differently. The answers below show how.",
                ]
            ),
            Entry(
                question: "What does \"reps left\" mean?",
                answer: [
                    "How many more good reps you could have done when you stopped the set. If you could have managed 10 but stopped at 8, you had 2 reps left.",
                    "\"Good\" is the key word. Once your form breaks down, the set is over, even if you could have forced out more.",
                    "Each exercise has an aim, like 2 reps left. Being honest about how close you got keeps your weights right. Rate sets easier than they were and the jumps get too big. Rate them harder and your progress stalls.",
                ]
            ),
            Entry(
                question: "Why do some weeks feel harder than others?",
                answer: [
                    "Strength and PowerJack programs group weeks into blocks. Each block has a few hard weeks that ask a little more of you each time, then a lighter week to recover. Here's a block from a 10-week program:",
                    .figure(.block),
                    "In the lighter week, your strength lifts drop to 3 sets of 5 at 70% of your max, and everything else does 2 fewer sets (never fewer than 2), with at least 3 reps left on every set. It's when your body catches up on the work, so it's worth doing.",
                    "The lighter week never changes your max. The next block picks up from the weights you finished on.",
                ]
            ),
            Entry(
                question: "How long is a block?",
                answer: [
                    "It depends on how long your program is. PowerJack fits the blocks to it, so every Strength or PowerJack program of 4 weeks or more ends on a lighter week.",
                    .figure(.programLengths),
                ]
            ),
            Entry(
                question: "Where do my starting weights come from?",
                answer: [
                    "If you've done an exercise in PowerJack in the last few months, even in another program, it starts from those sets.",
                    "If the exercise is new to you, week 1 finds your level. Pick a weight you think leaves about as many reps in the tank as the exercise's aim, and log what you actually did. Your weights for week 2 come from there.",
                    "Week 1 has fewer sets on purpose, and they build up over the weeks that follow. For your strength lifts, PowerJack works out your max from every program you've logged, and asks you to confirm it the first time a new program reaches the lift. If you don't know it, you work up to a hard set of 5 and it starts from there.",
                ]
            ),
            Entry(
                question: "How do Hypertrophy programs progress?",
                answer: [
                    "Reps first, then weight, one set at a time. Each set's next target comes from what you logged on it, so 7 and 5 reps become 8 and 6. Weight keeps your reps inside the range, and finishing with reps to spare adds sets on top.",
                    "When the weight goes up, it moves to the next weight your equipment can load. If that's a big jump, the reps come down to match.",
                    .figure(.hypertrophy),
                    "Hypertrophy programs have no blocks or lighter weeks. Each week is built from the one before it.",
                ]
            ),
            Entry(
                question: "How do Strength programs progress?",
                answer: [
                    "Your strength lifts, up to four, like the squat, bench press, deadlift and the first big lift of each day, run 3 warmups, then sets of 5 at 85% of your max.",
                    "The sets build through each block. In odd blocks you add a set of 5 each week, from 3 up to 5. In even blocks you keep 3 sets of 5 and add a heavier set of 3 at 90% each week, up to 2.",
                    .figure(.strength),
                    "Weights round to what each piece of equipment can load, set in Settings > My Gym > Equipment. Close variants of your main lifts, like a front squat, build muscle and add sets faster. Your other exercises add reps first, then weight, like in Hypertrophy programs.",
                ]
            ),
            Entry(
                question: "How fast does my max go up?",
                answer: [
                    "After each strength lift, your new max is the average of your working sets, with the reps you had left counted on every set, up to 3. Doing every set as planned never lowers it. Missing reps does.",
                    "How much it can rise in one session depends on your lifting level: up to 3% for beginners, 2% for intermediate lifters and 1% for advanced lifters. Strength comes more slowly the longer you've lifted, so this keeps your weights realistic. For example, an advanced lifter's 400 lb deadlift can reach about 412 lb in 3 weeks.",
                    "PowerJack works out your level from your lifting history in PowerJack, imported data and strength workouts in Apple Health. When none of it goes back a year, it asks you once. Change it any time in Settings > Personalization > Lifting Level.",
                ]
            ),
            Entry(
                question: "How do PowerJack programs progress?",
                answer: [
                    "Strength and muscle together. Your main lifts run sets of 5 from your max, building through each block like in Strength programs, and everything else builds muscle.",
                    .figure(.powerJack),
                ]
            ),
            Entry(
                question: "When will my Hypertrophy lift gain weight instead of reps?",
                answer: [
                    "Suppose your range is 8–12, you have two working sets at 100 lb, and you finish each workout with one good rep left and no pain. Here is one possible sequence if your equipment goes up in 5 lb steps.",
                    .figure(.repSteps),
                    "At 8 and 9 reps, both sets are below 10, the middle of the range. Each gains one rep. A week later, 9 and 10 becomes 10 and 11. If you complete those targets, both sets have reached the middle, so next time you get 105 lb with the same reps.",
                    "Below 200 lb, even one set reaching 85% of the top of the range can trigger the weight increase. At 200 lb or above, all sets must reach the middle. Until then, only the set with the fewest reps gains one. If the next available weight would take you below the range, you build reps until every set reaches the top.",
                ]
            ),
            Entry(
                question: "What changes in a lighter week?",
                answer: [
                    "Strength lifts go back to 3 sets of 5, at 70% of your max instead of 85%. Everything else keeps last week's weights and reps on 2 fewer sets, never fewer than 2.",
                    "For example, a 300 lb deadlift max means 3 sets of 5 at 210 lb, and four sets of eight curls at 30 lb become two sets of eight at 30 lb.",
                ]
            ),
            Entry(
                question: "What happens if something hurts?",
                answer: [
                    "Hard work burns, and fades soon after the set. Pain is different: sharp, in a joint, or still there after you rest. Rate it honestly, and PowerJack backs off until it settles.",
                    .figure(.pain),
                    "Once the pain settles, your weights build back up over the next few sessions.",
                    "PowerJack only changes your training. If pain is severe or doesn't go away, stop and see a health professional.",
                ]
            ),
            Entry(
                question: "What if I miss workouts or take a break?",
                answer: [
                    "Life happens. Skipped workouts aren't made up, and your plan carries on from where you are. After a longer break, PowerJack eases you back in.",
                    .figure(.breaks),
                ]
            ),
        ]),
        Topic(title: "Getting the Most Out of It", entries: [
            Entry(
                question: "How often should I train?",
                answer: [
                    "As often as you can keep up for the long run. Three workouts a week for years will take you much further than five a week now and then.",
                    "Choose a template with the number of days you can always make. You can move up to more days in a later program.",
                ]
            ),
            Entry(
                question: "How hard should I push?",
                answer: [
                    "Close to your limit, but never past good form. Aim for the reps left shown on each exercise. That's hard enough to build muscle and strength, and easy enough to recover from by next week.",
                    "Every rep should look like the first. Swinging, bouncing or cutting a rep short moves the work away from the muscle you're training and raises your odds of getting hurt.",
                ]
            ),
            Entry(
                question: "How do I get my ratings right?",
                answer: [
                    "Rate right after the last set, while you still remember how it felt, and rate the set you did, not the one you hoped for.",
                    "Count only good reps. If your form would have slipped on the next rep, that's 0 reps left.",
                    "Log the weight and reps you really did. Your next week is built from them, so honest numbers give you the right next step.",
                ]
            ),
            Entry(
                question: "Should I skip the lighter weeks?",
                answer: [
                    "No. They're meant to feel easy. Tiredness builds up quietly over the hard weeks, and the lighter week lets it wear off, so you start the next block fresher and ready to lift more.",
                ]
            ),
            Entry(
                question: "Can I change the plan?",
                answer: [
                    "Make it yours where it counts: swap exercises that don't feel right, pick your focus muscles, and set rest times that suit you.",
                    "Then let PowerJack set the weights and reps. They come from your own ratings, so following them is how your plan keeps fitting you.",
                ]
            ),
            Entry(
                question: "What about food and sleep?",
                answer: [
                    "Muscle grows and strength builds while you recover, not while you lift. Sleep well, and eat enough protein. For most people, the benefit levels off around 0.7 g per pound of body weight a day (1.6 g per kg).",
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
        // Keep docs/faq/faq-code-map.json in step: see scripts/faq/faq_check.py.
        Topic(title: "During a Workout", entries: [
            Entry(
                question: "Can I swap an exercise just for today?",
                answer: [
                    "Yes. If the equipment is busy, open the ••• menu and tap One-Time Substitute, then pick another exercise. It's only for this workout. Next week you're back on your usual exercise.",
                    .screenshot(.init(image: "FAQ/one-time-substitute", description: "The workout's ••• menu, with One-Time Substitute circled.")),
                    "Your sets keep their reps and take weights from the last time you did the new exercise. Changed your mind? Tap Undo Substitute in the same menu.",
                    "You can swap until you finish your first working set. To swap for good, use Change Exercise instead.",
                ]
            ),
        ]),
        Topic(title: "Programs", entries: [
            Entry(
                question: "What if I'm traveling?",
                answer: [
                    "Open your program, tap the ••• menu and choose Travel Mode. Your program pauses and picks up where you left off when you're back.",
                    .screenshot(.init(image: "FAQ/travel-mode", description: "The program's ••• menu, with Travel Mode circled.")),
                    "Pick the day you'll train again, then whether you want to train while you're away. If you do, choose what equipment you'll have, how long you can train and how many days a week, and PowerJack builds a short plan for the trip.",
                    "Plans changed? Choose Edit Travel in the same menu to change the dates or end it early.",
                ]
            ),
        ]),
        Topic(title: "Settings", entries: [
            Entry(
                question: "Why do the bars fade during a workout?",
                answer: [
                    "That's Fade Controls When Idle. During a workout, the top and bottom bars fade after a few seconds so your sets have the whole screen. Tap anywhere to bring them back.",
                    "It's off to start with. Turn it on or off in Settings > Appearance.",
                    .screenshot(.init(image: "FAQ/fade-controls", description: "Settings, Appearance, with Fade Controls When Idle circled.")),
                ]
            ),
        ]),
    ]
}
