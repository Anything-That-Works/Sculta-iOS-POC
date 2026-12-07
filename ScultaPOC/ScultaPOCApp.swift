import SwiftUI

@main
struct ScultaPOCApp: App {
    @StateObject private var engine = ScultaEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
        }
    }
}
