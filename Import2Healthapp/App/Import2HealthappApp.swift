import SwiftUI

@main
struct Import2HealthappApp: App {
    @StateObject private var model = ImportViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
    }
}
