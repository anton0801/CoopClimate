import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTab: Tab = .dashboard

    var body: some View {
        ZStack(alignment: .bottom) {
            contentTabs
            CustomTabBar(selected: $selectedTab)
        }
        .ignoresSafeArea(.keyboard)
    }
}

struct CustomTabBar: View {
    @Binding var selected: MainTabView.Tab
    @EnvironmentObject var appState: AppState

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTabView.Tab.allCases, id: \.self, content: makeButton)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 28)
        .background(
            Color.appCardBackground
                .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: -4)
        )
    }

    private func makeButton(_ tab: MainTabView.Tab) -> some View {
        let isSelected = (selected == tab)
        let animation = Animation.spring(response: 0.35, dampingFraction: 0.7)

        return Button {
            withAnimation(animation) { selected = tab }
        } label: {
            VStack(spacing: 4) {
                TabIconView(
                    icon: tab.icon,
                    isSelected: isSelected,
                    showBadge: tab == .alerts && !appState.activeAlerts.isEmpty
                )
                Text(tab.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(isSelected ? Color.appPrimary : Color.appTextInactive)
            }
            .frame(maxWidth: .infinity)
        }
        .scaleEffect(isSelected ? 1.05 : 1.0)
        .animation(animation, value: selected)
    }
}

private struct TabIconView: View {
    let icon: String
    let isSelected: Bool
    let showBadge: Bool

    var body: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(Color.appPrimary.opacity(0.15))
                    .frame(width: 44, height: 44)
            }
            ZStack(alignment: .topTrailing) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? Color.appPrimary : Color.appTextInactive)
                    .frame(width: 44, height: 44)

                if showBadge {
                    Circle()
                        .fill(Color.appDanger)
                        .frame(width: 8, height: 8)
                        .offset(x: 2, y: 0)
                }
            }
        }
    }
}

extension MainTabView {
    enum Tab: Int, CaseIterable, Hashable {
        case dashboard = 0
        case coops = 1
        case climate = 2
        case alerts = 3
        case settings = 4

        var icon: String {
            switch self {
            case .dashboard: return "house.fill"
            case .coops: return "building.2.fill"
            case .climate: return "thermometer.sun.fill"
            case .alerts: return "bell.badge.fill"
            case .settings: return "gearshape.fill"
            }
        }

        var title: String {
            switch self {
            case .dashboard: return "Dashboard"
            case .coops: return "Coops"
            case .climate: return "Climate"
            case .alerts: return "Alerts"
            case .settings: return "Settings"
            }
        }
    }

    @ViewBuilder
    var contentTabs: some View {
        TabView(selection: tabSelectionBinding) {
            DashboardView()
                .tag(Tab.dashboard.rawValue)
                .tabItem { EmptyView() }

            CoopsView()
                .tag(Tab.coops.rawValue)
                .tabItem { EmptyView() }

            ClimateView()
                .tag(Tab.climate.rawValue)
                .tabItem { EmptyView() }

            AlertsView()
                .tag(Tab.alerts.rawValue)
                .tabItem { EmptyView() }

            SettingsView()
                .tag(Tab.settings.rawValue)
                .tabItem { EmptyView() }
        }
    }

    var tabSelectionBinding: Binding<Int> {
        Binding(
            get: { selectedTab.rawValue },
            set: { selectedTab = Tab(rawValue: $0) ?? .dashboard }
        )
    }
}
