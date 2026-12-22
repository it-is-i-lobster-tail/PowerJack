import SwiftUI

/// Ask only when starting a new workout. Keep the question tied to that day if sync
/// replaces the Watch's copy or the other device starts a workout while it's open.
struct WorkoutReturnPrompt {
    let question: String
    let workout: Workout
    let syncID: UUID?

    init?(for workout: Workout, in program: Program) {
        guard workout.status == .planned, workout.locked,
              let question = program.returnPrompt(for: workout) else { return nil }
        self.question = question
        self.workout = workout
        syncID = workout.syncID
    }
}

extension View {
    func workoutReturnAlert(
        _ prompt: Binding<WorkoutReturnPrompt?>,
        in program: Program,
        start: @escaping (Workout, Bool) -> Void
    ) -> some View {
        let presented = Binding(
            get: { prompt.wrappedValue != nil },
            set: { if !$0 { prompt.wrappedValue = nil } }
        )
        return alert(prompt.wrappedValue?.question ?? "", isPresented: presented, presenting: prompt.wrappedValue) { request in
            let respond: (Bool) -> Void = { adjust in
                guard let current = Workout.current(request.workout, syncID: request.syncID, in: program),
                      current === program.nextWorkout else { return }
                start(current, adjust)
            }
            Button("No") { respond(false) }
            Button("Yes") { respond(true) }
        } message: { _ in
            Text("Choosing No turns off Adjust After Breaks. You can turn it back on in Settings › Personalization.")
        }
    }
}
