//
//  NoDistraApp.swift
//  NoDistra
//
 
import SwiftUI
 
@main
struct NoDistraApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasProfile: Bool
 
    init() {
        let stored = try? StorageManager.shared.loadUserProfile()
        _hasProfile = State(initialValue: stored != nil)
    }
 
    var body: some Scene {
        WindowGroup {
            if hasProfile {
                MainTabView()
            } else {
                OnboardingView(onComplete: {
                    hasProfile = true
                })
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Reevalúa al volver a la app por si se perdió algún inicio/fin de intervalo.
            if newPhase == .active, hasProfile {
                BlockEngine.reevaluate()
            }
        }
    }
}
 
struct MainTabView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Hoy", systemImage: "shield.lefthalf.filled") }
 
            WeeklyReportView()
                .tabItem { Label("Semana", systemImage: "chart.bar.fill") }
 
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
        }
    }
}
