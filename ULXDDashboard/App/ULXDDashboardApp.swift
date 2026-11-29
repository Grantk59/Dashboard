import SwiftUI

@main
struct ULXDDashboardApp: App {
    @State private var store = ReceiverStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepAwake") private var keepAwake = true

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environment(store)
                .preferredColorScheme(.dark)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = keepAwake
                    store.startAutoDiscovery()
                }
                .onChange(of: keepAwake) { _, on in
                    UIApplication.shared.isIdleTimerDisabled = on
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                UIApplication.shared.isIdleTimerDisabled = keepAwake
                store.reconnectAll()
            }
        }
    }
}
