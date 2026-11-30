import SwiftUI

@main
struct HealthMergeApp: App {
    @StateObject private var model = ImportViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
    }
}
