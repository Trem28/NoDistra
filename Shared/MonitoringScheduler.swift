//
//  MonitoringScheduler.swift
//  Solo target NoDistra
//
//  Programa el monitoreo con DeviceActivityCenter (API real de Screen Time).
//
 
import Foundation
import DeviceActivity
import FamilyControls
 
enum MonitoringScheduler {
 
    /// Duración mínima que acepta DeviceActivitySchedule.
    static let minimumWindowMinutes = 15
 
    /// Minutos entre la hora de dormir y la de despertar (cruza medianoche).
    /// Devuelve 0 si ambas horas son iguales (modo sueño desactivado).
    static func sleepWindowMinutes(sleepTime: Date, wakeTime: Date) -> Int {
        let cal = Calendar.current
        let s = cal.dateComponents([.hour, .minute], from: sleepTime)
        let w = cal.dateComponents([.hour, .minute], from: wakeTime)
        let sleepMin = (s.hour ?? 0) * 60 + (s.minute ?? 0)
        let wakeMin = (w.hour ?? 0) * 60 + (w.minute ?? 0)
 
        let diff = wakeMin - sleepMin
        if diff == 0 { return 0 }
        return diff > 0 ? diff : diff + 24 * 60
    }
 
    static func start(profile: UserProfile) throws {
        let center = DeviceActivityCenter()
        center.stopMonitoring()
 
        let selection = profile.activitySelection
        let cal = Calendar.current
 
        // Actividad diaria: 00:00 – 23:59, con un evento que salta al llegar al límite.
        let dailySchedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: true
        )
 
        let limit = profile.dailyLimitMinutes
        let dailyLimitEvent = DeviceActivityEvent(
            applications: selection.applicationTokens,
            categories: selection.categoryTokens,
            webDomains: selection.webDomainTokens,
            threshold: DateComponents(hour: limit / 60, minute: limit % 60)
        )
 
        try center.startMonitoring(
            .daily,
            during: dailySchedule,
            events: [.dailyLimit: dailyLimitEvent]
        )
 
        // Actividad de sueño: solo si la ventana es válida (>= 15 min).
        let window = sleepWindowMinutes(sleepTime: profile.sleepTime, wakeTime: profile.wakeTime)
        guard window >= minimumWindowMinutes else { return }
 
        let s = cal.dateComponents([.hour, .minute], from: profile.sleepTime)
        let w = cal.dateComponents([.hour, .minute], from: profile.wakeTime)
 
        let sleepSchedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: s.hour, minute: s.minute),
            intervalEnd: DateComponents(hour: w.hour, minute: w.minute),
            repeats: true
        )
 
        try center.startMonitoring(.sleep, during: sleepSchedule)
    }
 
    static func stop() {
        DeviceActivityCenter().stopMonitoring()
    }
}
