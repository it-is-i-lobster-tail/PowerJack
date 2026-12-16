//
//  LegalDocument.swift
//  PowerJack
//

import Foundation

// A titled legal page shown from Settings. Keep the privacy policy in sync with PRIVACY.md.
struct LegalDocument: Hashable {
    struct Section: Hashable {
        let heading: String
        let body: String
    }

    let title: String
    let lastUpdated: String
    let sections: [Section]
}

extension LegalDocument {
    static let privacyPolicy = LegalDocument(
        title: "Privacy Policy",
        lastUpdated: "December 16, 2026",
        sections: [
            Section(
                heading: "The Short Version",
                body: "You don't need a PowerJack account. PowerJack has no ads, collects no app usage analytics and does not track you across apps or websites. It does not sell your data. It can sync with your Apple Watch and iCloud, use Apple Health with your permission and share run details with Wind Run."
            ),
            Section(
                heading: "What PowerJack Stores on Your iPhone",
                body: "PowerJack stores your programs, templates, exercises, workout history and settings on your iPhone. The run details shared with Wind Run exclude your lifting programs, sets, weights and heart rate."
            ),
            Section(
                heading: "iCloud Backup",
                body: "PowerJack's iCloud Backup is on by default in Settings > Your Data. When you're signed in, it saves your programs, templates, workout history, custom exercises, equipment and resistance bands in your private iCloud database. You can restore them on a new iPhone or after reinstalling PowerJack. Apple handles this data under Apple's Privacy Policy.\n\nTurning backup off keeps your data on this iPhone. If you're signed in, PowerJack deletes its backup. If you're signed out, the switch turns off but PowerJack can't delete an earlier backup. If a connection error prevents deletion, the switch stays on.\n\nTurning backup off stops PowerJack from syncing run entries through iCloud. Existing shared entries and Wind Run's iCloud Sync setting stay unchanged. Direct Apple Watch sync and local sharing with Wind Run still work."
            ),
            Section(
                heading: "Live Activities",
                body: "PowerJack can show your exercise name, sets, weights or bands, reps or hold times, rest timer and available heart rate on your iPhone's Lock Screen and in the Dynamic Island. Someone who can see your screen may see those details. You can turn this off in Settings > Personalization > Dynamic Island & Lock Screen."
            ),
            Section(
                heading: "Apple Watch",
                body: "Your paired iPhone sends your Apple Watch a copy of your program, including workouts, exercises and any travel plan. It also sends settings, resistance bands and recent lifting records. Your watch sends back changes such as logged sets, workout edits and your ratings for effort and pain. With your permission, it can send heart rate readings to your iPhone during a workout.\n\nThe devices sync directly even when iCloud Backup is off. When your watch can't reach your paired iPhone, it keeps your workout changes and sends them when the two reconnect. With iCloud Backup on, the watch also syncs workout data through your private iCloud account.\n\nYour watch schedules rest and timed hold alerts. Rest alerts can show the exercise name and set details. If you turn on Trace Logging in Developer Tools, your watch also sends a diagnostic log to your iPhone."
            ),
            Section(
                heading: "Apple Health",
                body: "With your permission, PowerJack reads your heart rate to show it live and saves the date of your earliest strength workout from Health to estimate your lifting level.\n\nSave to Apple Health is on by default in Settings > Your Data. With your permission, PowerJack saves finished workouts to Health as strength training, including the time and any heart rate and active calorie data it recorded. It leaves out sets, weights and programs.\n\nTurning off Save to Apple Health stops PowerJack from saving new workouts to Health. It leaves existing workouts and your Health permissions unchanged. PowerJack can still read heart rate and workout data with your permission. It also asks for permission to write workouts because the live heart rate feature needs it."
            ),
            Section(
                heading: "Wind Run",
                body: "The apps share files on your iPhone, even offline. Wind Run shares the names, icons and IDs of saved workouts so you can pick one in PowerJack.\n\nWhen you start a workout with a run or add a run mid-workout, PowerJack creates a temporary entry for Wind Run. It includes the run's title, ID, status, dates and any time goal, distance goal or saved workout ID. PowerJack marks the entry skipped if you skip the run, remove it or finish without it.\n\nWhen you save the run, Wind Run adds your active time, distance and finish time to the entry. It leaves out your route. PowerJack keeps the active time and distance in your workout history, even if you delete the saved run in Wind Run.\n\nIn each iPhone app, open Settings > Your Data. Either PowerJack's iCloud Backup or Wind Run's iCloud Sync can copy entries to a separate, private part of your iCloud account. Each switch controls only its own app.\n\nWind Run sends waiting runs to your paired Apple Watch. Offline, the watch saves finished runs and sends them to Wind Run on your iPhone when it reconnects. Once the watch has received a run list, it can also check and update existing iCloud entries, even with both phone switches off.\n\nNeither app has a button to delete a temporary entry. PowerJack removes the entry from your iPhone after copying the result. The apps also clear local entries that have been waiting, finished or skipped for over a week. This cleanup leaves saved runs and workout history intact.\n\nCleanup can sync to iCloud. Turning both switches off doesn't erase shared entries already in iCloud. They can stay there after the local entries expire."
            ),
            Section(
                heading: "Third Parties",
                body: "PowerJack does not automatically send your training data to the developer. Optional Trace Logging records taps and screens on your devices for troubleshooting. These logs stay on your devices unless you share them. When you share a file or link, you choose who gets it. Anyone with a copy can read it."
            ),
            Section(
                heading: "Children",
                body: "PowerJack is intended only for adults 18 and older."
            ),
            Section(
                heading: "Open Source",
                body: "PowerJack is open source, so anyone can check this policy against the code at https://github.com/it-is-i-lobster-tail/PowerJack."
            ),
            Section(
                heading: "Changes and Contact",
                body: "If this policy changes, the new version will be posted with a new date. Questions can be raised as an issue on the PowerJack GitHub repository."
            ),
        ]
    )

    static let termsAndConditions = LegalDocument(
        title: "Terms and Conditions",
        lastUpdated: "October 5, 2026",
        sections: [
            Section(
                heading: "Agreement",
                body: "By using PowerJack you agree to these terms. If you do not agree, do not use the app."
            ),
            Section(
                heading: "Adults Only",
                body: "PowerJack is only for people 18 and older. By using it, you confirm that you are at least 18."
            ),
            Section(
                heading: "Not Medical Advice",
                body: "PowerJack is a workout log, not a doctor, coach or physical therapist. Nothing in the app is medical, health or professional fitness advice, and it does not diagnose, treat or prevent any condition."
            ),
            Section(
                heading: "See a Medical Provider First",
                body: "Talk to a doctor or other qualified medical provider before starting any training program, and before changing one. This matters most if you are pregnant, injured, recovering from surgery, taking medication, or have any heart, blood pressure, joint or other health condition."
            ),
            Section(
                heading: "Train at Your Own Risk",
                body: "Strength training, especially hard training close to failure, carries a real risk of injury, illness and death. You choose your exercises, weights, sets, reps and rest, and you voluntarily accept every risk of training, whether or not you follow anything shown in the app."
            ),
            Section(
                heading: "Stop if Something Is Wrong",
                body: "Stop exercising right away if you feel pain, chest pain or pressure, shortness of breath, dizziness, faintness, nausea, numbness, or anything else that feels wrong. Get medical help if it does not pass quickly. Do not train through pain."
            ),
            Section(
                heading: "Train Safely",
                body: "Follow all rules, posted instructions and staff directions at your gym. Follow the manufacturer's instructions for all equipment and check it before use. Use proper form, collars, safety pins or arms, and a spotter for heavy or near-failure sets. Warm up, stay within your ability, and never train alone in a way that could trap you under a weight."
            ),
            Section(
                heading: "No Guarantees",
                body: "Progression, rest times and other suggestions in PowerJack are general and may not suit you. Results are not guaranteed. Use your own judgment and adjust or skip anything that is not right for you."
            ),
            Section(
                heading: "Provided As Is",
                body: "PowerJack is provided free and \"as is\", without warranties of any kind, express or implied, including fitness for a particular purpose. The app may contain errors, and your data may be lost. Keep your own records of anything important."
            ),
            Section(
                heading: "Limitation of Liability",
                body: "To the fullest extent allowed by law, the developer and contributors are not liable for any injury, illness, death, loss of data, or any direct, indirect, incidental or consequential damages arising from your use of PowerJack or from any exercise you do. You release them from all such claims."
            ),
            Section(
                heading: "Changes",
                body: "These terms may change. Using PowerJack after a change means you accept the new terms. If any part of these terms cannot be enforced, the rest still applies."
            ),
        ]
    )
}
