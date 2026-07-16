import SwiftUI

@main
struct CoopClimateApp: App {
    @StateObject private var appState: AppState = AppState()
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(appState.preferredColorScheme)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var flowModel = LaunchFlowModel()

    var body: some View {
        LaunchFlowView()
            .environmentObject(flowModel)
    }
}
