import SwiftUI

@main
struct Import2HealthApp: App {
    @StateObject private var model = ImportViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
    }
}
