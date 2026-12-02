import Foundation
 
// MARK: - Errores de almacenamiento
enum StorageError: Error, LocalizedError {
    case encodingFailed(String)
    case decodingFailed(String)
    case userDefaultsUnavailable
    case profileNotFound
    case blockStateNotFound
 
    var errorDescription: String? {
        switch self {
        case .encodingFailed(let detail):
            return "No se pudo codificar el objeto a JSON: \(detail)"
        case .decodingFailed(let detail):
            return "No se pudo decodificar el objeto desde JSON: \(detail)"
        case .userDefaultsUnavailable:
            return "El App Group compartido no está disponible. Verifica la configuración de las capabilities en Xcode."
        case .profileNotFound:
            return "No se encontró un perfil de usuario guardado."
        case .blockStateNotFound:
            return "No se encontró un estado de bloqueo guardado."
        }
    }
}
 
// MARK: - StorageManager
/// Gestor centralizado de persistencia para la app principal y las extensiones.
/// Utiliza el App Group compartido para que `DeviceActivityMonitor` y
/// `ShieldConfiguration` lean y escriban el mismo estado que la app.
final class StorageManager {
 
    // MARK: - Singleton thread-safe
    static let shared = StorageManager()
 
    // MARK: - Identificador del App Group
    /// Debe coincidir exactamente con el App Group de los entitlements de cada target.
    static let appGroupIdentifier = "group.com.Trem28.NoDistra.digitaldetox"
 
    // MARK: - Claves de UserDefaults
    private enum Keys {
        static let userProfile = "dd_user_profile"
        static let blockState = "dd_block_state"
        static let onboardingCompleted = "dd_onboarding_completed"
        static let lastSyncTimestamp = "dd_last_sync_timestamp"
        static let dailyLimitDay = "dd_daily_limit_reached_day"
    }
 
    // MARK: - Cola serial para operaciones atómicas
    private let queue = DispatchQueue(
        label: "com.Trem28.NoDistra.storage",
        qos: .userInitiated
    )
 
    // MARK: - UserDefaults del App Group
    private var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: StorageManager.appGroupIdentifier)
    }
 
    // MARK: - Codificadores
    private lazy var encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        // Aunque AppModels ya codifica Date como TimeInterval, esta
        // estrategia protege cualquier modelo futuro que use Date.
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
 
    private lazy var decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
 
    // MARK: - Inicializador privado
    private init() {}
 
    // MARK: - UserProfile
 
    /// Guarda el perfil de usuario en el App Group compartido.
    func saveUserProfile(_ profile: UserProfile) throws {
        try queue.sync {
            guard let defaults = sharedDefaults else {
                throw StorageError.userDefaultsUnavailable
            }
            do {
                let data = try encoder.encode(profile)
                defaults.set(data, forKey: Keys.userProfile)
                defaults.synchronize()
            } catch {
                throw StorageError.encodingFailed(error.localizedDescription)
            }
        }
    }
 
    /// Carga el perfil de usuario guardado. Devuelve `nil` si no existe.
    func loadUserProfile() throws -> UserProfile? {
        try queue.sync {
            guard let defaults = sharedDefaults else {
                throw StorageError.userDefaultsUnavailable
            }
            guard let data = defaults.data(forKey: Keys.userProfile) else {
                return nil
            }
            do {
                return try decoder.decode(UserProfile.self, from: data)
            } catch {
                throw StorageError.decodingFailed(error.localizedDescription)
            }
        }
    }
 
    // MARK: - BlockState
 
    /// Guarda el estado de bloqueo actual.
    func saveBlockState(_ state: BlockState) throws {
        try queue.sync {
            guard let defaults = sharedDefaults else {
                throw StorageError.userDefaultsUnavailable
            }
            do {
                let data = try encoder.encode(state)
                defaults.set(data, forKey: Keys.blockState)
                defaults.synchronize()
            } catch {
                throw StorageError.encodingFailed(error.localizedDescription)
            }
        }
    }
 
    /// Carga el estado de bloqueo. Devuelve `nil` si no hay bloqueo activo.
    func loadBlockState() throws -> BlockState? {
        try queue.sync {
            guard let defaults = sharedDefaults else {
                throw StorageError.userDefaultsUnavailable
            }
            guard let data = defaults.data(forKey: Keys.blockState) else {
                return nil
            }
            do {
                return try decoder.decode(BlockState.self, from: data)
            } catch {
                throw StorageError.decodingFailed(error.localizedDescription)
            }
        }
    }
 
    // MARK: - Onboarding
 
    func isOnboardingCompleted() -> Bool {
        queue.sync {
            sharedDefaults?.bool(forKey: Keys.onboardingCompleted) ?? false
        }
    }
 
    func setOnboardingCompleted(_ completed: Bool) {
        queue.sync {
            sharedDefaults?.set(completed, forKey: Keys.onboardingCompleted)
            sharedDefaults?.synchronize()
        }
    }
 
    // MARK: - Anti-Bypass (timestamp de referencia)
 
    func saveLastSyncTimestamp(_ date: Date) {
        queue.sync {
            sharedDefaults?.set(date.timeIntervalSince1970, forKey: Keys.lastSyncTimestamp)
            sharedDefaults?.synchronize()
        }
    }
 
    func loadLastSyncTimestamp() -> Date? {
        queue.sync {
            guard let defaults = sharedDefaults,
                  defaults.object(forKey: Keys.lastSyncTimestamp) != nil else {
                return nil
            }
            let interval = defaults.double(forKey: Keys.lastSyncTimestamp)
            return Date(timeIntervalSince1970: interval)
        }
    }
 
    // MARK: - Límite diario alcanzado (escrito por la extensión, leído por la app)
 
    /// Guarda el día (yyyy-MM-dd) en que se alcanzó el límite diario.
    func markDailyLimitReached(dayKey: String) {
        queue.sync {
            sharedDefaults?.set(dayKey, forKey: Keys.dailyLimitDay)
            sharedDefaults?.synchronize()
        }
    }
 
    /// Devuelve el día (yyyy-MM-dd) en que se alcanzó el límite, o nil.
    func dailyLimitReachedDay() -> String? {
        queue.sync {
            sharedDefaults?.string(forKey: Keys.dailyLimitDay)
        }
    }
 
    // MARK: - Limpieza controlada
 
    /// Elimina el perfil y el estado de bloqueo. Útil para depuración.
    func resetAllData() {
        queue.sync {
            guard let defaults = sharedDefaults else { return }
            defaults.removeObject(forKey: Keys.userProfile)
            defaults.removeObject(forKey: Keys.blockState)
            defaults.removeObject(forKey: Keys.onboardingCompleted)
            defaults.removeObject(forKey: Keys.lastSyncTimestamp)
            defaults.removeObject(forKey: Keys.dailyLimitDay)
            defaults.synchronize()
        }
    }
}
