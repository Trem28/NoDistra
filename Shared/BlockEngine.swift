//
//  BlockEngine.swift
//  Shared (targets: NoDistra y DeviceActivityMonitor)
//
//  Decide si hay que bloquear y aplica el escudo real con ManagedSettingsStore.
//

import Foundation
import DeviceActivity
import FamilyControls
import ManagedSettings

// MARK: - Nombres compartidos entre la app y la extensión

extension DeviceActivityName {
    static let daily = DeviceActivityName("noDistra.daily")
    static let sleep = DeviceActivityName("noDistra.sleep")
}

extension DeviceActivityEvent.Name {
    static let dailyLimit = DeviceActivityEvent.Name("noDistra.dailyLimit")
}

extension ManagedSettingsStore.Name {
    static let noDistra = ManagedSettingsStore.Name("noDistra")
}

// MARK: - Utilidades de tiempo

enum BlockTime {

    /// true si `now` cae dentro de la ventana de sueño. Si dormir == despertar no hay ventana.
    static func isSleepWindow(now: Date, sleepTime: Date, wakeTime: Date) -> Bool {
        let cal = Calendar.current
        let n = cal.dateComponents([.hour, .minute], from: now)
        let s = cal.dateComponents([.hour, .minute], from: sleepTime)
        let w = cal.dateComponents([.hour, .minute], from: wakeTime)

        let nowMin = (n.hour ?? 0) * 60 + (n.minute ?? 0)
        let sleepMin = (s.hour ?? 23) * 60 + (s.minute ?? 0)
        let wakeMin = (w.hour ?? 7) * 60 + (w.minute ?? 0)

        if sleepMin == wakeMin { return false }
        if sleepMin < wakeMin { return nowMin >= sleepMin && nowMin < wakeMin }
        return nowMin >= sleepMin || nowMin < wakeMin
    }

    static func nextWakeTime(now: Date, wakeTime: Date) -> Date {
        let cal = Calendar.current
        let w = cal.dateComponents([.hour, .minute], from: wakeTime)
        let candidate = cal.date(
            bySettingHour: w.hour ?? 7,
            minute: w.minute ?? 0,
            second: 0,
            of: now
        ) ?? now.addingTimeInterval(8 * 3600)

        if now >= candidate {
            return cal.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return candidate
    }

    static func nextMidnight(after date: Date) -> Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        return cal.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(86_400)
    }

    static func dayKey(for date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

// MARK: - Aplicación del escudo (bloqueo real)

enum BlockApplier {
    private static let store = ManagedSettingsStore(named: .noDistra)

    static func apply(_ selection: FamilyActivitySelection) {
        store.shield.applications =
            selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories =
            selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
        store.shield.webDomains =
            selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
    }

    static func clear() {
        store.clearAllSettings()
    }
}

// MARK: - Motor de decisión

enum BlockEngine {

    /// Reevalúa el estado y aplica o retira el escudo.
    /// Se llama desde la extensión (inicio/fin de intervalo, umbral) y desde la app (al abrir).
    static func reevaluate(now: Date = Date()) {
        let storage = StorageManager.shared

        guard let profile = try? storage.loadUserProfile() else { return }
        let selection = profile.activitySelection

        // 1. Modo sueño: tiene prioridad.
        if BlockTime.isSleepWindow(now: now, sleepTime: profile.sleepTime, wakeTime: profile.wakeTime) {
            BlockApplier.apply(selection)
            save(BlockState(
                isActive: true,
                reason: .sleepMode,
                unlockTime: BlockTime.nextWakeTime(now: now, wakeTime: profile.wakeTime),
                message: "Modo Sueño activo. Descansa y vuelve por la mañana."
            ))
            return
        }

        // 2. Límite diario alcanzado hoy.
        if storage.dailyLimitReachedDay() == BlockTime.dayKey(for: now) {
            BlockApplier.apply(selection)
            save(BlockState(
                isActive: true,
                reason: .dailyLimit,
                unlockTime: BlockTime.nextMidnight(after: now),
                message: "Has agotado tu límite diario. Nos vemos mañana."
            ))
            return
        }

        // 3. Sin restricciones.
        BlockApplier.clear()
        save(BlockState(isActive: false, reason: .cooldown, unlockTime: now, message: ""))
    }

    private static func save(_ state: BlockState) {
        try? StorageManager.shared.saveBlockState(state)
    }
}
