//
//  ShieldConfigurationExtension.swift
//  NoDistraShield (target creado con la plantilla "Shield Configuration Extension")
//
//  Debe quedar como NSExtensionPrincipalClass: $(PRODUCT_MODULE_NAME).ShieldConfigurationExtension
//
 
import ManagedSettings
import ManagedSettingsUI
import UIKit
 
class ShieldConfigurationExtension: ShieldConfigurationDataSource {
 
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeConfiguration()
    }
 
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }
 
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeConfiguration()
    }
 
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }
 
    // MARK: - Contenido según el estado compartido
 
    private func makeConfiguration() -> ShieldConfiguration {
        var title = "App bloqueada"
        var subtitle = "Esta app está restringida por tu configuración de bienestar."
 
        if let state = try? StorageManager.shared.loadBlockState(), state.isActive {
            switch state.reason {
            case .sleepMode:
                title = "Modo Sueño"
                subtitle = "¡Hora de dormir! Ve a descansar para rendir al máximo mañana."
            case .dailyLimit:
                title = "Límite diario agotado"
                subtitle = "Has agotado tu límite diario de distracción."
            case .cooldown, .coolingPause:
                title = "Pausa de scrolling"
                subtitle = "Tómate una pausa de 1 hora."
            }
 
            let remaining = state.unlockTime.timeIntervalSince(Date())
            if remaining > 0 {
                let hours = Int(remaining) / 3600
                let minutes = (Int(remaining) % 3600) / 60
                subtitle += " Se desbloquea en \(hours)h \(minutes)m."
            }
        }
 
        return ShieldConfiguration(
            backgroundBlurStyle: .systemMaterialDark,
            backgroundColor: nil,
            icon: UIImage(systemName: "shield.fill"),
            title: ShieldConfiguration.Label(text: title, color: .white),
            subtitle: ShieldConfiguration.Label(text: subtitle, color: .lightGray),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Entendido", color: .black),
            primaryButtonBackgroundColor: .systemGreen,
            secondaryButtonLabel: nil
        )
    }
}
 
