import SwiftUI

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(SlumberAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
