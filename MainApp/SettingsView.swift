//
//  SettingsView.swift
//  Solo target NoDistra
//
//  Edición de límite, horario de sueño y apps. Se bloquea mientras haya un bloqueo activo
//  para que no se pueda saltar el límite cambiando la configuración.
//

import SwiftUI
import FamilyControls
import ManagedSettingsUI

struct SettingsView: View {
    @State private var profile: UserProfile?
    @State private var dailyLimit = 60
    @State private var sleepTime = Date()
    @State private var wakeTime = Date()
    @State private var selection = FamilyActivitySelection()
    @State private var showPicker = false
    @State private var isLocked = false
    @State private var unlockTime: Date?
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if isLocked {
                    Section {
                        Label("Configuración bloqueada", systemImage: "lock.fill")
                            .foregroundStyle(.red)
                        if let unlockTime {
                            Text("Hay un bloqueo activo. Podrás editar a las \(unlockTime.formatted(date: .omitted, time: .shortened)).")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Stepper(value: $dailyLimit, in: 5...480, step: 5) {
                        Text(formatMinutes(dailyLimit))
                    }
                } header: {
                    Text("Límite diario")
                } footer: {
                    Text("Al llegar a este tiempo de uso, tus apps se bloquean hasta medianoche.")
                }

                Section {
                    DatePicker("Dormir", selection: $sleepTime, displayedComponents: .hourAndMinute)
                    DatePicker("Despertar", selection: $wakeTime, displayedComponents: .hourAndMinute)
                } header: {
                    Text("Modo sueño")
                } footer: {
                    Text("Debe durar al menos 15 minutos. Si dormir y despertar son iguales, el modo sueño se desactiva.")
                }

                Section("Apps y sitios a limitar") {
                    Button {
                        showPicker = true
                    } label: {
                        Label("Elegir apps", systemImage: "apps.iphone")
                    }

                    ForEach(Array(selection.applicationTokens), id: \.self) { token in
                        Label(token).labelStyle(.titleAndIcon)
                    }
                    ForEach(Array(selection.categoryTokens), id: \.self) { token in
                        Label(token).labelStyle(.titleAndIcon)
                    }
                    ForEach(Array(selection.webDomainTokens), id: \.self) { token in
                        Label(token).labelStyle(.titleAndIcon)
                    }
                }

                Section {
                    Button("Guardar cambios", action: save)
                        .frame(maxWidth: .infinity)
                }
            }
            .disabled(isLocked)
            .navigationTitle("Ajustes")
            .familyActivityPicker(isPresented: $showPicker, selection: $selection)
            .onAppear(perform: load)
            .alert(
                "NoDistra",
                isPresented: Binding(
                    get: { alertMessage != nil },
                    set: { if !$0 { alertMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    // MARK: - Carga

    private func load() {
        if let stored = try? StorageManager.shared.loadUserProfile() {
            profile = stored
            dailyLimit = stored.dailyLimitMinutes
            sleepTime = stored.sleepTime
            wakeTime = stored.wakeTime
            selection = stored.activitySelection
        }

        if let state = try? StorageManager.shared.loadBlockState(),
           state.isActive, state.unlockTime > Date() {
            isLocked = true
            unlockTime = state.unlockTime
        } else {
            isLocked = false
            unlockTime = nil
        }
    }

    // MARK: - Guardado

    private func save() {
        guard let current = profile else { return }

        let nothingSelected = selection.applicationTokens.isEmpty
            && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
        guard !nothingSelected else {
            alertMessage = "Elige al menos una app, categoría o sitio para limitar."
            return
        }

        let window = MonitoringScheduler.sleepWindowMinutes(sleepTime: sleepTime, wakeTime: wakeTime)
        guard window == 0 || window >= MonitoringScheduler.minimumWindowMinutes else {
            alertMessage = "La ventana de sueño debe durar al menos 15 minutos."
            return
        }

        do {
            let updated = try UserProfile(
                displayName: current.displayName,
                dailyLimitMinutes: dailyLimit,
                sleepTime: sleepTime,
                wakeTime: wakeTime,
                coolingPauseDuration: current.coolingPauseDuration,
                activitySelection: selection
            )
            try StorageManager.shared.saveUserProfile(updated)
            try MonitoringScheduler.start(profile: updated)
            BlockEngine.reevaluate()
            profile = updated
            alertMessage = "Cambios guardados."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        if minutes >= 60 {
            let h = minutes / 60
            let m = minutes % 60
            return m == 0 ? "\(h) h" : "\(h) h \(m) min"
        }
        return "\(minutes) min"
    }
}
