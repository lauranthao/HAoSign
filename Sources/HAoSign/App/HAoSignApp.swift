import SwiftUI

// HAoSign iOS entry point.
// No launch animation: WindowGroup opens straight onto ContentView.
@main
struct HAoSignApp: App {
    @StateObject private var router = IncomingFileRouter()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(router)
                .onOpenURL { url in
                    router.receive(url)
                }
        }
    }
}
