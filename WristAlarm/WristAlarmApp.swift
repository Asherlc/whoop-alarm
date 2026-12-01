import SwiftUI

@main
struct WristAlarmApp: App {
    @State private var model: AlarmModel
    @State private var recurring: RecurringAlarmModel

    init() {
        let strap = AlarmModel()
        _model = State(initialValue: strap)
        _recurring = State(initialValue: RecurringAlarmModel(strap: strap))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, recurring: recurring)
        }
    }
}
