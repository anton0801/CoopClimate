import SwiftUI

struct NotificationPrePromptView: View {
    let allowAction: () -> Void
    let skipAction: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = min(geometry.size.width * 0.88, 360)

            ZStack {
                Image("NotBG")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()

                VStack(spacing: 0) {
                    Spacer()

                    VStack(spacing: 14) {
                        Text("ALLOW NOTIFICATIONS ABOUT\nBONUSES AND PROMOS")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .multilineTextAlignment(.center)
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)

                        Text("Stay tuned with best offers from our casino")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .italic()
                            .multilineTextAlignment(.center)
                            .foregroundColor(.white.opacity(0.92))

                        Button(action: allowAction) {
                            Image("Button")
                                .resizable()
                                .scaledToFit()
                                .frame(width: contentWidth)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .padding(.top, 6)

                        Button(action: skipAction) {
                            Text("SKIP")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundColor(Color.white.opacity(0.55))
                                .frame(width: contentWidth * 0.72)
                                .padding(.vertical, 14)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(Color.black.opacity(0.28))
                                )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, max(geometry.safeAreaInsets.bottom, 24) + 16)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
    }
}

#Preview {
    NotificationPrePromptView(allowAction: {}, skipAction: {})
}
