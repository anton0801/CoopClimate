import SwiftUI

struct LaunchFlowView: View {
    @EnvironmentObject private var model: LaunchFlowModel

    var body: some View {
        Group {
            switch model.state {
            case .loading:
                LoadingScreenView(phase: .loading)
                    .onAppear { model.startIfNeeded() }

            case .noInternetFirstRun:
                LoadingScreenView(phase: .offline)
                    .onAppear { model.startOfflineRetryIfNeeded() }

            case .stub:
                MainTabView()

            case .notificationPrePrompt(let url):
                NotificationPrePromptView(
                    allowAction: { model.requestNotificationsThenOpenWeb(url: url) },
                    skipAction: { model.skipNotificationsThenOpenWeb(url: url) }
                )

            case .web(let url):
                WebContainerView(url: url)
            }
        }
    }
}

#Preview {
    LaunchFlowView()
        .environmentObject(LaunchFlowModel())
}

