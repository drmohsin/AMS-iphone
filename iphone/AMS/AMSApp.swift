import SwiftUI

@main
struct AMSApp: App {
    @StateObject private var store = AMSApp.makeStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            HomeView().environmentObject(store).tint(.accent)
        }
        .onChange(of: phase) { now in
            if now != .active { store.finishExcel() }
        }
    }

    @MainActor private static func makeStore() -> Store {
        #if DEBUG
        // For the automatic tests only: made-up students in a temporary folder.
        if ProcessInfo.processInfo.arguments.contains("-demo") { return Demo.store() }
        #endif
        return Store()
    }
}
