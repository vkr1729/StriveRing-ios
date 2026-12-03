import SwiftUI

@main
struct StriveRingApp: App {
    @State private var store: SessionStore = {
        let environment = ProcessInfo.processInfo.environment
        let isUITesting = environment["STRIVERING_UITESTING"] == "1"
        let isUnitTesting = environment["XCTestConfigurationFilePath"] != nil && !isUITesting
        if isUnitTesting || isUITesting {
            return SessionStore(fileURL: nil)
        }
        do {
            return SessionStore(fileURL: try SessionStore.defaultFileURL())
        } catch {
            fatalError("Unable to locate StriveRing's local store: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
                .environment(store)
        }
    }
}

struct RootView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasSeeded = false
    @State private var isShowingLoadError = false

    var body: some View {
        TabView {
            Tab("Today", systemImage: "circle.circle") {
                NavigationStack { TodayView() }
            }

            Tab("Timeline", systemImage: "clock.arrow.circlepath") {
                NavigationStack { TimelineView() }
            }

            Tab("Trends", systemImage: "chart.bar.xaxis") {
                NavigationStack { TrendsView() }
            }
        }
        .tint(Color.srBrand)
        // Liquid Glass tab bar collapses while reading long lists (iOS 26+).
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: scenePhase) { _, phase in
            // Timers don't fire while suspended; catch the clock (and any
            // runaway threshold crossed in the background) up on return.
            if phase == .active { SessionManager.shared.refresh() }
        }
        .task {
            guard !hasSeeded else { return }
            hasSeeded = true

            // Clean reset if requested by automated tests
            if ProcessInfo.processInfo.environment["STRIVERING_UITEST_RESET"] == "1" {
                store.deleteAll()
            }
            isShowingLoadError = store.loadError != nil
        }
        .alert("Couldn't Read Saved Sessions", isPresented: $isShowingLoadError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.loadError ?? "")
        }
    }
}
