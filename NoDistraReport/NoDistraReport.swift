//
//  NoDistraReport.swift
//  NoDistraReport (target "Device Activity Report Extension")
//
//  Esta extensión es la única que puede leer el uso real de cada app.
//  Dibuja las vistas que la app principal embebe con DeviceActivityReport.
//
 
import DeviceActivity
import SwiftUI
import Charts
import ManagedSettings
import ManagedSettingsUI
 
// MARK: - Contextos (deben coincidir con los de la app)
 
extension DeviceActivityReport.Context {
    static let noDistraToday = Self("NoDistra.today")
    static let noDistraWeek = Self("NoDistra.week")
}
 
// MARK: - Punto de entrada
 
@main
struct NoDistraReport: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        TodayReportScene { summary in
            TodayReportView(summary: summary)
        }
        WeekReportScene { summary in
            WeekReportView(summary: summary)
        }
    }
}
 
// MARK: - Modelo de datos del reporte
 
struct AppUsage: Identifiable {
    let id = UUID()
    let token: ApplicationToken
    let duration: TimeInterval
}
 
struct DayUsage: Identifiable {
    let id = UUID()
    let date: Date
    let duration: TimeInterval
}
 
struct UsageSummary {
    var total: TimeInterval = 0
    var days: [DayUsage] = []
    var apps: [AppUsage] = []
    var limitMinutes: Int? = nil
}
 
// MARK: - Cálculo a partir de los datos de Screen Time
 
enum UsageSummaryBuilder {
 
    static func build(from data: DeviceActivityResults<DeviceActivityData>) async -> UsageSummary {
        let calendar = Calendar.current
        var total: TimeInterval = 0
        var perDay: [Date: TimeInterval] = [:]
        var perApp: [ApplicationToken: TimeInterval] = [:]
 
        for await activity in data {
            for await segment in activity.activitySegments {
                let day = calendar.startOfDay(for: segment.dateInterval.start)
                perDay[day, default: 0] += segment.totalActivityDuration
                total += segment.totalActivityDuration
 
                for await category in segment.categories {
                    for await application in category.applications {
                        if let token = application.application.token {
                            perApp[token, default: 0] += application.totalActivityDuration
                        }
                    }
                }
            }
        }
 
        var summary = UsageSummary()
        summary.total = total
        summary.days = perDay
            .map { DayUsage(date: $0.key, duration: $0.value) }
            .sorted { $0.date < $1.date }
        summary.apps = perApp
            .map { AppUsage(token: $0.key, duration: $0.value) }
            .sorted { $0.duration > $1.duration }
 
        // El límite diario se lee del App Group; si no se puede leer, no se muestra la barra.
        if let profile = try? StorageManager.shared.loadUserProfile() {
            summary.limitMinutes = profile.dailyLimitMinutes
        }
        return summary
    }
}
 
// MARK: - Escenas
 
struct TodayReportScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .noDistraToday
    let content: (UsageSummary) -> TodayReportView
 
    func makeConfiguration(
        representing data: DeviceActivityResults<DeviceActivityData>
    ) async -> UsageSummary {
        await UsageSummaryBuilder.build(from: data)
    }
}
 
struct WeekReportScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .noDistraWeek
    let content: (UsageSummary) -> WeekReportView
 
    func makeConfiguration(
        representing data: DeviceActivityResults<DeviceActivityData>
    ) async -> UsageSummary {
        await UsageSummaryBuilder.build(from: data)
    }
}
 
// MARK: - Utilidades de formato
 
fileprivate func formatDuration(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds / 60)
    if minutes >= 60 {
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
    return "\(minutes) min"
}
 
// MARK: - Vista "Hoy"
 
struct TodayReportView: View {
    let summary: UsageSummary
 
    private var progress: Double {
        guard let limit = summary.limitMinutes, limit > 0 else { return 0 }
        return min(summary.total / Double(limit * 60), 1)
    }
 
    private var tint: Color {
        progress >= 1 ? .red : (progress >= 0.75 ? .orange : .green)
    }
 
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Uso de hoy")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(formatDuration(summary.total))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
 
                if let limit = summary.limitMinutes {
                    ProgressView(value: progress)
                        .tint(tint)
                    Text("\(formatDuration(summary.total)) de \(limit) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
 
            Divider()
 
            if summary.apps.isEmpty {
                Text("Todavía no hay uso registrado hoy en tus apps limitadas.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Más usadas hoy")
                    .font(.headline)
                ForEach(summary.apps.prefix(5)) { app in
                    HStack {
                        Label(app.token)
                            .labelStyle(.titleAndIcon)
                        Spacer()
                        Text(formatDuration(app.duration))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
    }
}
 
// MARK: - Vista "Semana"
 
struct WeekReportView: View {
    let summary: UsageSummary
 
    private var averageSeconds: TimeInterval {
        summary.days.isEmpty ? 0 : summary.total / Double(summary.days.count)
    }
 
    private func barColor(for day: DayUsage) -> Color {
        guard let limit = summary.limitMinutes else { return .accentColor }
        return day.duration / 60 >= Double(limit) ? .red : .accentColor
    }
 
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 24) {
                stat(title: "Total 7 días", value: formatDuration(summary.total))
                stat(title: "Promedio diario", value: formatDuration(averageSeconds))
            }
 
            Chart {
                ForEach(summary.days) { day in
                    BarMark(
                        x: .value("Día", day.date, unit: .day),
                        y: .value("Minutos", day.duration / 60)
                    )
                    .foregroundStyle(barColor(for: day))
                }
 
                if let limit = summary.limitMinutes {
                    RuleMark(y: .value("Límite", limit))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(.red)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                }
            }
            .frame(height: 200)
 
            if summary.limitMinutes != nil {
                Text("Línea roja: tu límite diario. Las barras rojas son días en que lo alcanzaste.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
 
            Divider()
 
            if summary.apps.isEmpty {
                Text("Aún no hay uso registrado esta semana en tus apps limitadas.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Más usadas esta semana")
                    .font(.headline)
                ForEach(summary.apps.prefix(6)) { app in
                    HStack {
                        Label(app.token)
                            .labelStyle(.titleAndIcon)
                        Spacer()
                        Text(formatDuration(app.duration))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
    }
 
    private func stat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
        }
    }
}
