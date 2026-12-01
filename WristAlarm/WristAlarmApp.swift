import SwiftUI

@main
struct WristAlarmApp: App {
    @State private var model: AlarmModel
    @State private var account: DofekAccount
    @State private var recurring: RecurringAlarmModel

    init() {
        let strap = AlarmModel()
        let account = DofekAccount()
        _model = State(initialValue: strap)
        _account = State(initialValue: account)
        _recurring = State(initialValue: RecurringAlarmModel(account: account, strap: strap))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, account: account, recurring: recurring)
        }
    }
}
