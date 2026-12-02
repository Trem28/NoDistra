//
//  WeeklyReportView.swift
//  Solo target NoDistra
//
//  Reporte semanal con datos reales: lo dibuja la extensión NoDistraReport.
//
 
import SwiftUI
import DeviceActivity
 
struct WeeklyReportView: View {
    @State private var profile: UserProfile?
 
    var body: some View {
        NavigationStack {
            ScrollView {
                DeviceActivityReport(.noDistraWeek, filter: ReportFilters.week(for: profile))
                    .frame(height: 600)
                    .padding()
            }
            .navigationTitle("Semana")
            .onAppear {
                profile = try? StorageManager.shared.loadUserProfile()
            }
        }
    }
}
