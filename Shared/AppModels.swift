import Foundation
import FamilyControls
 
// MARK: - Error de modelos
public enum ModelError: Error, LocalizedError {
    case nonPositiveDailyLimit
    case penaltyTooShort
    case saveFailed
    case loadFailed
 
    public var errorDescription: String? {
        switch self {
        case .nonPositiveDailyLimit:
            return "El límite diario debe ser mayor a cero."
        case .penaltyTooShort:
            return "La penalización es demasiado corta."
        case .saveFailed:
            return "No se pudieron guardar los datos."
        case .loadFailed:
            return "No se pudieron cargar los datos."
        }
    }
}
 
// MARK: - Razones de Bloqueo
public enum BlockReason: String, Codable, CaseIterable, Equatable, Sendable {
    case coolingPause = "pausa_enfriamiento"
    case dailyLimit = "limite_diario"
    case sleepMode = "modo_sueno"
    case cooldown = "cooldown"
}
 
// MARK: - Estado de Bloqueo
public struct BlockState: Codable, Equatable, Sendable {
    public var isActive: Bool
    public var reason: BlockReason
    public var unlockTime: Date
    public var message: String
 
    public init(isActive: Bool, reason: BlockReason, unlockTime: Date, message: String) {
        self.isActive = isActive
        self.reason = reason
        self.unlockTime = unlockTime
        self.message = message
    }
}
 
// MARK: - Perfil de Usuario
/// `activitySelection` guarda los tokens opacos que entrega `FamilyActivityPicker`.
/// Screen Time no expone bundle identifiers: los tokens son la única forma de
/// monitorear y bloquear apps, y solo son válidos en este dispositivo.
public struct UserProfile: Codable, Equatable {
    public var displayName: String
    public var dailyLimitMinutes: Int
    public var sleepTime: Date
    public var wakeTime: Date
    public var coolingPauseDuration: TimeInterval
    public var activitySelection: FamilyActivitySelection
 
    public init(
        displayName: String = "Usuario",
        dailyLimitMinutes: Int = 60,
        sleepTime: Date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(23 * 3600),
        wakeTime: Date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(7 * 3600),
        coolingPauseDuration: TimeInterval = 3600,
        activitySelection: FamilyActivitySelection = FamilyActivitySelection()
    ) throws {
        guard dailyLimitMinutes > 0 else { throw ModelError.nonPositiveDailyLimit }
        guard coolingPauseDuration >= 3600 else { throw ModelError.penaltyTooShort }
 
        self.displayName = displayName
        self.dailyLimitMinutes = dailyLimitMinutes
        self.sleepTime = sleepTime
        self.wakeTime = wakeTime
        self.coolingPauseDuration = coolingPauseDuration
        self.activitySelection = activitySelection
    }
}
