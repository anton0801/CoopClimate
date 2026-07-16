import SwiftUI

enum LoadingScreenPhase {
    case loading
    case offline
}

private enum LaunchAsset {
    static let background = "LoadBG"
    static let loader = "Load"
    static let alert = "alert"
}

private enum LaunchLayout {
    static let contentWidthRatio: CGFloat = 0.72
    static let maxContentWidth: CGFloat = 320
    static let verticalSpacing: CGFloat = 14
    static let progressHeight: CGFloat = 10
    static let bottomPadding: CGFloat = 40
}

private struct GradientProgressBar: View {
    var progress: Double

    private var fillGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.appPrimaryHighlight,
                Color.appPrimary,
                Color.appPrimaryActive,
                Color(hex: "FACC15"),
                Color.appOrangeLight
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width * CGFloat(min(max(progress, 0), 1))

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(hex: "064E3B").opacity(0.55),
                                Color(hex: "065F46").opacity(0.45)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    }

                Capsule(style: .continuous)
                    .fill(fillGradient)
                    .frame(width: max(width, progress > 0 ? 10 : 0))
                    .shadow(color: Color.appPrimary.opacity(0.4), radius: 5, x: 0, y: 2)
            }
        }
        .frame(height: LaunchLayout.progressHeight)
        .animation(.easeOut(duration: 0.25), value: progress)
    }
}

struct LoadingScreenView: View {
    let phase: LoadingScreenPhase

    @State private var progress: Double = 0

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = min(
                geometry.size.width * LaunchLayout.contentWidthRatio,
                LaunchLayout.maxContentWidth
            )

            ZStack {
                backgroundLayer

                if phase == .offline {
                    Image(LaunchAsset.alert)
                        .resizable()
                        .scaledToFit()
                        .frame(width: contentWidth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Connection problem")
                } else {
                    VStack(spacing: LaunchLayout.verticalSpacing) {
                        Spacer()

                        Image(LaunchAsset.loader)
                            .resizable()
                            .scaledToFit()
                            .frame(width: contentWidth)
                            .accessibilityLabel("Loading")

                        GradientProgressBar(progress: progress)
                            .frame(width: contentWidth)
                    }
                    .padding(.bottom, max(geometry.safeAreaInsets.bottom, 24) + LaunchLayout.bottomPadding)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .onAppear { restartProgressIfNeeded() }
        .onChange(of: phase) { _ in restartProgressIfNeeded() }
    }

    private var backgroundLayer: some View {
        Image(LaunchAsset.background)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
    }

    private func restartProgressIfNeeded() {
        guard phase == .loading else {
            progress = 0
            return
        }

        progress = 0
        withAnimation(.easeInOut(duration: 2.4)) {
            progress = 0.92
        }
    }
}

#Preview("Loading") {
    LoadingScreenView(phase: .loading)
}

#Preview("Offline") {
    LoadingScreenView(phase: .offline)
}
