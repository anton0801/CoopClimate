import SwiftUI

struct NoInternetView: View {
    var body: some View {
        LoadingScreenView(phase: .offline)
    }
}

#Preview {
    NoInternetView()
}
