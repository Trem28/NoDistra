//
//  DashboardView.swift
//  Solo target NoDistra
//
 
import SwiftUI
import DeviceActivity
import FamilyControls
 
// MARK: - Contextos del reporte
// Deben coincidir exactamente con los definidos en la extensión NoDistraReport.
extension DeviceActivityReport.Context {
    static let noDistraToday = Self("NoDistra.today")
    static let noDistraWeek = Self("NoDistra.week")
}
 
// MARK: - Filtros del reporte
enum ReportFilters {
 
    /// Uso de hoy, solo de las apps/categorías/sitios que el usuario eligió.
    static func today(for profile: UserProfile?) -> DeviceActivityFilter {
        let cal = Calendar.current
        let interval = cal.dateInterval(of: .day, for: Date())
            ?? DateInterval(start: cal.startOfDay(for: Date()), duration: 86_400)
        return make(interval: interval, profile: profile)
    }
 
    /// Últimos 7 días, incluido hoy.
    static func week(for profile: UserProfile?) -> DeviceActivityFilter {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        let end = cal.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)
        return make(interval: DateInterval(start: start, end: end), profile: profile)
    }
 
    private static func make(interval: DateInterval, profile: UserProfile?) -> DeviceActivityFilter {
        let selection = profile?.activitySelection ?? FamilyActivitySelection()
        return DeviceActivityFilter(
            segment: .daily(during: interval),
            users: .all,
            devices: .all,
            applications: selection.applicationTokens,
            categories: selection.categoryTokens,
            webDomains: selection.webDomainTokens
        )
    }
}
 
// MARK: - Pantalla "Hoy"
struct DashboardView: View {
    @Environment(\.scenePhase) private var scenePhase
 
    @State private var profile: UserProfile?
    @State private var blockState: BlockState?
    @State private var authStatus = AuthorizationCenter.shared.authorizationStatus
    @State private var errorMessage: String?
 
    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
 
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if authStatus != .approved {
                        authorizationBanner
                    }
                    statusCard
                    reportCard
                    rulesCard
                }
                .padding()
            }
            .navigationTitle("NoDistra")
            .refreshable { reload() }
            .onAppear(perform: reload)
            .onReceive(ticker) { _ in reload() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { reload() }
            }
            .alert(
                "No se pudo completar",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("Entendido", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
 
    // MARK: - Estado de bloqueo
 
    private var isBlocked: Bool {
        guard let state = blockState else { return false }
        return state.isActive && state.unlockTime > Date()
    }
 
    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let state = blockState, isBlocked {
                Label(title(for: state.reason), systemImage: "lock.shield.fill")
                    .font(.headline)
                    .foregroundStyle(.red)
                Text(state.message)
                Text("Se desbloquea a las \(state.unlockTime.formatted(date: .omitted, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Label("Sin bloqueo activo", systemImage: "checkmark.shield.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                Text("Tus apps están disponibles. Se bloquearán al llegar a tu límite diario o en tu horario de sueño.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
 
    private func title(for reason: BlockReason) -> String {
        switch reason {
        case .dailyLimit: return "Límite diario agotado"
        case .sleepMode: return "Modo Sueño"
        case .coolingPause, .cooldown: return "Pausa activa"
        }
    }
 
    // MARK: - Reporte de uso real (extensión NoDistraReport)
 
    private var reportCard: some View {
        DeviceActivityReport(.noDistraToday, filter: ReportFilters.today(for: profile))
            .frame(height: 380)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
 
    // MARK: - Reglas activas
 
    @ViewBuilder
    private var rulesCard: some View {
        if let profile {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tus reglas").font(.headline)
                ruleRow("Límite diario", "\(profile.dailyLimitMinutes) min", "timer")
 
                let window = MonitoringScheduler.sleepWindowMinutes(
                    sleepTime: profile.sleepTime,
                    wakeTime: profile.wakeTime
                )
                if window >= MonitoringScheduler.minimumWindowMinutes {
                    ruleRow(
                        "Modo sueño",
                        "\(profile.sleepTime.formatted(date: .omitted, time: .shortened)) – \(profile.wakeTime.formatted(date: .omitted, time: .shortened))",
                        "moon.zzz.fill"
                    )
                } else {
                    ruleRow("Modo sueño", "Desactivado", "moon.zzz")
                }
 
                let total = profile.activitySelection.applicationTokens.count
                    + profile.activitySelection.categoryTokens.count
                    + profile.activitySelection.webDomainTokens.count
                ruleRow("Elementos limitados", "\(total)", "apps.iphone")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
 
    private func ruleRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }
 
    // MARK: - Permiso de Screen Time
 
    private var authorizationBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Screen Time no está autorizado", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("Sin este permiso NoDistra no puede monitorear ni bloquear apps. Si lo negaste, también puedes activarlo en Ajustes > Screen Time.")
                .font(.footnote)
            Button("Autorizar de nuevo", action: requestAuthorization)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
 
    private func requestAuthorization() {
        Task { @MainActor in
            do {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                authStatus = AuthorizationCenter.shared.authorizationStatus
                if let profile {
                    try MonitoringScheduler.start(profile: profile)
                }
                reload()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
 
    // MARK: - Carga
 
    private func reload() {
        BlockEngine.reevaluate()
        profile = try? StorageManager.shared.loadUserProfile()
        blockState = try? StorageManager.shared.loadBlockState()
        authStatus = AuthorizationCenter.shared.authorizationStatus
    }
}
