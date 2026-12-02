//
//  ShieldManager.swift
//
//  Motor de bloqueo para iOS: Pausa de Enfriamiento, Límite Diario Agotado y Modo Sueño.
//  Usa ManagedSettings para forzar restricciones, DeviceActivity para observación de uso,
//  persistencia en App Group, HMAC en Keychain y detección anti-bypass por manipulación horaria.
//

import Foundation
import ManagedSettings
import FamilyControls
import DeviceActivity
import Combine
import CryptoKit
import Security
import Dispatch

// MARK: - Errores

public enum ShieldError: Error, LocalizedError {
    case invalidConfiguration
    case invalidState(String)
    case stateIntegrityFailed
    case appGroupUnavailable
    case storageError(Error)
    case keychainUnavailable
    case blockPolicyUnavailable
    case activeBlockPreventsChange
    case invalidUsageDuration
    case timeServiceUnavailable

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "La configuración del escudo no es válida."
        case .invalidState(let message):
            return "El estado persistido no es válido: \(message)"
        case .stateIntegrityFailed:
            return "La integridad del estado persistido falló. El escudo entra en modo seguro."
        case .appGroupUnavailable:
            return "El App Group no está disponible o no está declarado en el entitlements."
        case .storageError(let error):
            return "Error de almacenamiento del escudo: \(error.localizedDescription)"
        case .keychainUnavailable:
            return "No fue posible leer o crear la clave HMAC en Keychain."
        case .blockPolicyUnavailable:
            return "No hay una política de bloqueo de apps disponible en este dispositivo."
        case .activeBlockPreventsChange:
            return "No se puede modificar la configuración o reiniciar contadores con un bloqueo activo."
        case .invalidUsageDuration:
            return "La duración registrada no es válida."
        case .timeServiceUnavailable:
            return "No fue posible consultar el tiempo de referencia."
        }
    }
}

// MARK: - Razones y alcances de bloqueo

public enum BlockReason: String, Codable, CaseIterable, Equatable, Sendable {
    case coolingPause = "pausa_enfriamiento"
    case dailyExhaustion = "limite_diario"
    case sleepMode = "modo_sueno"
}

public enum BlockScope: String, Codable, Equatable, Sendable {
    case global
    case app
}

// MARK: - Política de límite diario agotado

public enum DailyExhaustionPolicy: Codable, Equatable, Sendable {
    /// Bloquea hasta las 00:00 del día siguiente en la zona local del dispositivo.
    case untilMidnight

    /// Bloquea una duración fija. La especificación exige 6 horas como duración estándar.
    case fixed(TimeInterval)
}

// MARK: - Perfil de app supervisada

public struct AppProfile: Codable, Hashable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var bundleIdentifier: String
    public var isDistractor: Bool
    public var isWhitelisted: Bool

    public init(
        id: String? = nil,
        name: String,
        bundleIdentifier: String,
        isDistractor: Bool = true,
        isWhitelisted: Bool = false
    ) {
        self.id = id ?? bundleIdentifier
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.isDistractor = isDistractor
        self.isWhitelisted = isWhitelisted
    }
}

// MARK: - Perfil de usuario

public struct UserProfile: Codable, Equatable, Sendable {
    public var displayName: String
    public var dailyLimitMinutes: Int
    public var sleepHour: Int
    public var sleepMinute: Int
    public var wakeHour: Int
    public var wakeMinute: Int
    public var dailyExhaustionPolicy: DailyExhaustionPolicy
    public var coolingPauseDuration: TimeInterval
    public var sessionLimitMinutes: Int
    public var monitoredApps: [AppProfile]

    public init(
        displayName: String,
        dailyLimitMinutes: Int,
        sleepHour: Int,
        sleepMinute: Int,
        wakeHour: Int,
        wakeMinute: Int,
        dailyExhaustionPolicy: DailyExhaustionPolicy,
        coolingPauseDuration: TimeInterval,
        sessionLimitMinutes: Int,
        monitoredApps: [AppProfile]
    ) {
        self.displayName = displayName
        self.dailyLimitMinutes = dailyLimitMinutes
        self.sleepHour = sleepHour
        self.sleepMinute = sleepMinute
        self.wakeHour = wakeHour
        self.wakeMinute = wakeMinute
        self.dailyExhaustionPolicy = dailyExhaustionPolicy
        self.coolingPauseDuration = coolingPauseDuration
        self.sessionLimitMinutes = sessionLimitMinutes
        self.monitoredApps = monitoredApps
    }

    public static var `default`: UserProfile {
        UserProfile(
            displayName: "Usuario",
            dailyLimitMinutes: 60,
            sleepHour: 23,
            sleepMinute: 0,
            wakeHour: 7,
            wakeMinute: 0,
            dailyExhaustionPolicy: .fixed(6 * 3600),
            coolingPauseDuration: 3600,
            sessionLimitMinutes: 5,
            monitoredApps: []
        )
    }
}

// MARK: - Configuración del motor

public struct ShieldConfiguration: Codable, Equatable, Sendable {
    public var dailyLimitMinutes: Int
    public var coolingPauseDuration: TimeInterval
    public var dailyExhaustionPolicy: DailyExhaustionPolicy
    public var clockToleranceSeconds: TimeInterval
    public var sessionLimitMinutes: Int
    public var timeServerURLs: [URL]

    public init(
        dailyLimitMinutes: Int = 60,
        coolingPauseDuration: TimeInterval = 3600,
        dailyExhaustionPolicy: DailyExhaustionPolicy = .fixed(6 * 3600),
        clockToleranceSeconds: TimeInterval = 30,
        sessionLimitMinutes: Int = 5,
        timeServerURLs: [URL] = [
            URL(string: "https://www.apple.com")!,
            URL(string: "https://www.icloud.com")!
        ]
    ) {
        self.dailyLimitMinutes = dailyLimitMinutes
        self.coolingPauseDuration = coolingPauseDuration
        self.dailyExhaustionPolicy = dailyExhaustionPolicy
        self.clockToleranceSeconds = clockToleranceSeconds
        self.sessionLimitMinutes = sessionLimitMinutes
        self.timeServerURLs = timeServerURLs
    }

    public static var `default`: ShieldConfiguration {
        ShieldConfiguration()
    }
}

// MARK: - Bloqueo activo

public struct ShieldBlock: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var reason: BlockReason
    public var scope: BlockScope
    public var appName: String?
    public var bundleIdentifiers: [String]
    public var activatedAt: Date
    public var endsAt: Date
    public var duration: TimeInterval
    public var consumedBeforeBlock: Int
    public var activatedMonotonic: Double?

    public init(
        id: String,
        reason: BlockReason,
        scope: BlockScope,
        appName: String?,
        bundleIdentifiers: [String],
        activatedAt: Date,
        endsAt: Date,
        duration: TimeInterval,
        consumedBeforeBlock: Int,
        activatedMonotonic: Double?
    ) {
        self.id = id
        self.reason = reason
        self.scope = scope
        self.appName = appName
        self.bundleIdentifiers = bundleIdentifiers
        self.activatedAt = activatedAt
        self.endsAt = endsAt
        self.duration = duration
        self.consumedBeforeBlock = consumedBeforeBlock
        self.activatedMonotonic = activatedMonotonic
    }
}

// MARK: - Ancla de integridad temporal

struct IntegrityAnchor: Codable, Equatable, Sendable {
    var sequence: UInt64
    var wallTime: Date
    var localWallTime: Date
    var monotonicSeconds: Double
}

// MARK: - Estado persistido del motor

public struct ShieldState: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var config: ShieldConfiguration
    public var triggeredDay: Date?
    public var cooldownStartedAt: Date?
    public var cooldownEndsAt: Date?
    public var consumedBeforeBlock: Int
    public var dailyUsageDate: Date?
    public var dailyUsageSeconds: Int
    public var sessionSeconds: [String: Int]
    public var blocks: [ShieldBlock]
    public var integrityAnchor: IntegrityAnchor?
    var hmac: Data

    public init(config: ShieldConfiguration) {
        self.version = ShieldState.currentVersion
        self.config = config
        self.triggeredDay = nil
        self.cooldownStartedAt = nil
        self.cooldownEndsAt = nil
        self.consumedBeforeBlock = 0
        self.dailyUsageDate = nil
        self.dailyUsageSeconds = 0
        self.sessionSeconds = [:]
        self.blocks = []
        self.integrityAnchor = nil
        self.hmac = Data()
    }

    func canonicalData() throws -> Data {
        var copy = self
        copy.hmac = Data()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(copy)
    }

    func verifyIntegrity(secret: Data) throws {
        let canonical = try canonicalData()
        let key = SymmetricKey(data: secret)
        let expected = HMAC<SHA256>.authenticationCode(for: canonical, key: key)
        guard expected == Data(hmac) else {
            throw ShieldError.stateIntegrityFailed
        }
        try validate()
    }

    func validate() throws {
        guard version == ShieldState.currentVersion else {
            throw ShieldError.invalidState("Versión de estado no soportada.")
        }

        guard config.dailyLimitMinutes > 0 else {
            throw ShieldError.invalidState("El límite diario debe ser mayor que cero.")
        }

        guard config.coolingPauseDuration == 3600 else {
            throw ShieldError.invalidState("La pausa de enfriamiento debe durar exactamente 60 minutos.")
        }

        guard config.sessionLimitMinutes > 0 else {
            throw ShieldError.invalidState("El límite de sesión debe ser mayor que cero.")
        }

        guard config.clockToleranceSeconds > 0 else {
            throw ShieldError.invalidState("La tolerancia de reloj debe ser mayor que cero.")
        }

        guard dailyUsageSeconds >= 0 else {
            throw ShieldError.invalidState("El uso diario no puede ser negativo.")
        }

        guard consumedBeforeBlock >= 0 else {
            throw ShieldError.invalidState("El tiempo consumido antes del bloqueo no puede ser negativo.")
        }

        if let cooldownStartedAt, let cooldownEndsAt {
            guard cooldownStartedAt <= cooldownEndsAt else {
                throw ShieldError.invalidState("El rango de penalización diario es inválido.")
            }
        }

        for block in blocks {
            guard block.activatedAt <= block.endsAt else {
                throw ShieldError.invalidState("Un bloque tiene rango de tiempo inválido.")
            }
            guard block.duration >= 0 else {
                throw ShieldError.invalidState("Un bloque tiene duración negativa.")
            }
            guard !block.bundleIdentifiers.contains(where: { $0.isEmpty }) else {
                throw ShieldError.invalidState("Un bloque tiene un bundle identifier vacío.")
            }
        }
    }
}

// MARK: - Estado público observable

public struct ShieldPublicState: Codable, Equatable, Sendable {
    public var blocked: Bool
    public var dailyLimitMinutes: Int
    public var dailyUsageSeconds: Int
    public var penaltyEndsAt: Date?
    public var activeBlocks: [ShieldBlock]
    public var timeTamperDetected: Bool
    public var policyError: String?
    public var stateError: String?

    public init(
        blocked: Bool,
        dailyLimitMinutes: Int,
        dailyUsageSeconds: Int,
        penaltyEndsAt: Date?,
        activeBlocks: [ShieldBlock],
        timeTamperDetected: Bool,
        policyError: String?,
        stateError: String?
    ) {
        self.blocked = blocked
        self.dailyLimitMinutes = dailyLimitMinutes
        self.dailyUsageSeconds = dailyUsageSeconds
        self.penaltyEndsAt = penaltyEndsAt
        self.activeBlocks = activeBlocks
        self.timeTamperDetected = timeTamperDetected
        self.policyError = policyError
        self.stateError = stateError
    }
}

// MARK: - Payload del escudo

public struct ShieldPayload: Codable, Equatable, Sendable {
    public var appName: String
    public var usedSeconds: Int
    public var blocksUntil: Date
    public var now: Date
    public var sanction: String
    public var dailyLimitSeconds: Int

    public init(
        appName: String,
        usedSeconds: Int,
        blocksUntil: Date,
        now: Date,
        sanction: String,
        dailyLimitSeconds: Int
    ) {
        self.appName = appName
        self.usedSeconds = usedSeconds
        self.blocksUntil = blocksUntil
        self.now = now
        self.sanction = sanction
        self.dailyLimitSeconds = dailyLimitSeconds
    }
}

// MARK: - Decisión de apertura de app

public struct AppAccessDecision: Codable, Equatable, Sendable {
    public var allowed: Bool
    public var app: String
    public var reason: String?
    public var blocksUntil: Date?
    public var shield: ShieldPayload?
    public var currentSessionSeconds: Int?
    public var sessionLimitMinutes: Int?

    public init(
        allowed: Bool,
        app: String,
        reason: String?,
        blocksUntil: Date?,
        shield: ShieldPayload?,
        currentSessionSeconds: Int?,
        sessionLimitMinutes: Int?
    ) {
        self.allowed = allowed
        self.app = app
        self.reason = reason
        self.blocksUntil = blocksUntil
        self.shield = shield
        self.currentSessionSeconds = currentSessionSeconds
        self.sessionLimitMinutes = sessionLimitMinutes
    }
}

// MARK: - Resultado de registro de uso

public struct UsageRecord: Codable, Equatable, Sendable {
    public var app: String
    public var registeredSeconds: Int
    public var dailyTotalSeconds: Int
    public var blocked: Bool
    public var reason: String?
    public var blockedUntil: Date?
    public var blockActivated: Bool

    public init(
        app: String,
        registeredSeconds: Int,
        dailyTotalSeconds: Int,
        blocked: Bool,
        reason: String?,
        blockedUntil: Date?,
        blockActivated: Bool
    ) {
        self.app = app
        self.registeredSeconds = registeredSeconds
        self.dailyTotalSeconds = dailyTotalSeconds
        self.blocked = blocked
        self.reason = reason
        self.blockedUntil = blockedUntil
        self.blockActivated = blockActivated
    }
}

// MARK: - Reloj monótono

enum MonotonicClock {
    static func seconds() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }
}

// MARK: - Keychain HMAC

final class ShieldKeychain {
    private static let service = "com.digitaldetox.shield.integrity"
    private static let account = "state-hmac-v1"

    static func loadOrCreateSecret() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecSuccess, let data = item as? Data {
            return data
        }

        if status == errSecItemNotFound {
            var bytes = [UInt8](repeating: 0, count: 32)
            let randomStatus = SecRandomCopyBytes(kSecRandomDefault, 32, &bytes)
            guard randomStatus == errSecSuccess else {
                throw ShieldError.keychainUnavailable
            }

            let secret = Data(bytes)
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: secret,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
            ]

            let addStatus = SecItemAdd(addQuery as CFDictionary)
            guard addStatus == errSecSuccess else {
                throw ShieldError.keychainUnavailable
            }

            return secret
        }

        throw ShieldError.keychainUnavailable
    }
}

// MARK: - Almacenamiento compartido anti-manipulación

final class SharedShieldStorage {
    private let fileManager = FileManager.default
    private let stateURL: URL
    private let secret: Data

    init(groupID: String) throws {
        guard let containerURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) else {
            throw ShieldError.appGroupUnavailable
        }

        try fileManager.createDirectory(
            at: containerURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )

        self.stateURL = containerURL.appendingPathComponent("ShieldState.json", directoryHint: .end)
        self.secret = try ShieldKeychain.loadOrCreateSecret()
    }

    func load() throws -> ShieldState? {
        guard fileManager.fileExists(atPath: stateURL.path) else {
            return nil
        }

        let data = try Data(contentsOf: stateURL)
        let state = try JSONDecoder().decode(ShieldState.self, from: data)
        try state.verifyIntegrity(secret: secret)
        return state
    }

    func save(_ state: ShieldState) throws {
        try state.validate()

        let canonical = try state.canonicalData()
        let key = SymmetricKey(data: secret)
        let mac = HMAC<SHA256>.authenticationCode(for: canonical, key: key)

        var signedState = state
        signedState.hmac = Data(mac)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(signedState)

        do {
            try data.write(to: stateURL, options: [.atomic, .completeFileProtection])
        } catch {
            throw ShieldError.storageError(error)
        }
    }
}

// MARK: - Autoridad de tiempo anti-bypass

struct TimeAuthority: Sendable {
    var tolerance: TimeInterval
    var endpoints: [URL]

    func trustedNow(
        localNow: Date,
        monotonic: Double,
        anchor: IntegrityAnchor?
    ) async -> (date: Date, suspected: Bool) {
        var suspected = false

        if let anchor {
            let wallDelta = localNow.timeIntervalSince(anchor.localWallTime)
            let monotonicDelta = monotonic - anchor.monotonicSeconds
            if abs(wallDelta - monotonicDelta) > tolerance {
                suspected = true
            }
        }

        let networkDates = await fetchNetworkDates()

        if !networkDates.isEmpty {
            let median = medianDate(networkDates)
            let drift = localNow.timeIntervalSince(median)
            if abs(drift) > tolerance {
                suspected = true
            }
            return (median, suspected)
        }

        if suspected, let anchor {
            let projected = anchor.wallTime.addingTimeInterval(monotonic - anchor.monotonicSeconds)
            return (projected, suspected)
        }

        return (localNow, suspected)
    }

    private func fetchNetworkDates() async -> [Date] {
        let endpoints = self.endpoints
        return await withTaskGroup(of: Result<Date, Error>.self) { group in
            for url in endpoints {
                group.addTask {
                    do {
                        let date = try await Self.fetchHTTPDate(from: url)
                        return .success(date)
                    } catch {
                        return .failure(error)
                    }
                }
            }

            var dates: [Date] = []
            for await result in group {
                if case .success(let date) = result {
                    dates.append(date)
                }
            }
            return dates
        }
    }

    private static func fetchHTTPDate(from url: URL) async throws -> Date {
        guard #available(iOS 15.0, macOS 12.0, *) else {
            throw ShieldError.timeServiceUnavailable
        }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw ShieldError.timeServiceUnavailable
        }

        guard let dateHeader = http.allHeaderFields["Date"] as? String else {
            throw ShieldError.timeServiceUnavailable
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"

        guard let date = formatter.date(from: dateHeader) else {
            throw ShieldError.timeServiceUnavailable
        }

        return date
    }

    private func medianDate(_ dates: [Date]) -> Date {
        guard !dates.isEmpty else { return Date() }
        let sorted = dates.sorted { $0.timeIntervalSinceReferenceDate < $1.timeIntervalSinceReferenceDate }
        return sorted[sorted.count / 2]
    }
}

// MARK: - Política de bloqueo de apps

protocol AppBlockPolicy {
    func syncDesiredBlockedBundleIdentifiers(
        _ desired: Set<String>,
        within allowed: Set<String>
    ) async throws
}

struct ManagedSettingsPolicy: AppBlockPolicy {
    func syncDesiredBlockedBundleIdentifiers(
        _ desired: Set<String>,
        within allowed: Set<String>
    ) async throws {
        #if canImport(ManagedSettings)
        if #available(iOS 16.0, macOS 13.0, *) {
            guard let store = ManagedSettingsStore() as? ManagedSettingsStore,
                  let list = store.managedAppBlockList else {
                throw ShieldError.blockPolicyUnavailable
            }

            let currentItems = list.items
            let currentIDs = Set(currentItems.compactMap { $0.bundleIdentifier })

            for item in currentItems {
                let id = item.bundleIdentifier
                guard allowed.contains(id), !desired.contains(id) else { continue }
                list.removeItem(item)
            }

            for id in desired where allowed.contains(id) && !currentIDs.contains(id) {
                let item = ManagedAppBlockListItem(
                    bundleIdentifier: id,
                    managedApplicationName: id
                )
                list.addItem(item)
            }

            return
        }
        #endif

        throw ShieldError.blockPolicyUnavailable
    }
}

// MARK: - Puente DeviceActivity

final class DeviceActivityBridge {
    private var task: Task<Void, Never>?

    func startMonitoring(
        apps: [AppProfile],
        onUsage: @escaping @MainActor (String, TimeInterval) -> Void
    ) {
        stop()

        #if canImport(DeviceActivity)
        if #available(iOS 15.0, macOS 12.0, *) {
            let allowedBundleIDs = Set(apps.map { $0.bundleIdentifier })

            task = Task { [weak self] in
                do {
                    let request = DeviceActivity.Request(category: .applicationInUse)
                    _ = try await DeviceActivity.shared.request(for: request)

                    DeviceActivity.shared.observe(.applicationInUse, options: .all) { activity in
                        guard let identifier = activity.identifier,
                              allowedBundleIDs.contains(identifier) else {
                            return
                        }

                        let duration = activity.isRunning ? activity.duration : 0
                        Task { @MainActor in
                            onUsage(identifier, duration)
                        }
                    }
                } catch {
                    // DeviceActivity puede no estar habilitada por entitlements o contexto.
                    // El motor sigue funcionando y puede recibir uso desde otras fuentes reales.
                }
            }
        }
        #endif
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}

// MARK: - ShieldManager

@MainActor
public final class ShieldManager: ObservableObject {
    public static let stateDidChangeNotification = Notification.Name("ShieldManager.stateDidChange")

    @Published public private(set) var publicState: ShieldPublicState

    public private(set) var configuration: ShieldConfiguration
    public private(set) var profile: UserProfile

    private var state: ShieldState
    private let storage: SharedShieldStorage
    private let policy: AppBlockPolicy
    private let timeAuthority: TimeAuthority
    private let calendar = Calendar.current

    private var lastTrustedNow: Date?
    private var lastTamperDetected = false
    private var lastPolicyError: String?
    private var lastStateError: String?
    private var engineTask: Task<Void, Never>?
    private let deviceActivityBridge = DeviceActivityBridge()

    public init(
        appGroupIdentifier: String,
        configuration: ShieldConfiguration? = nil,
        profile: UserProfile? = nil
    ) throws {
        let baseConfiguration = configuration ?? ShieldConfiguration.default
        try Self.validateConfiguration(baseConfiguration)

        let baseProfile = profile ?? UserProfile.default

        self.configuration = baseConfiguration
        self.profile = baseProfile
        self.storage = try SharedShieldStorage(groupID: appGroupIdentifier)
        self.policy = ManagedSettingsPolicy()
        self.timeAuthority = TimeAuthority(
            tolerance: baseConfiguration.clockToleranceSeconds,
            endpoints: baseConfiguration.timeServerURLs
        )

        var loadedState: ShieldState?
        do {
            loadedState = try storage.load()
        } catch {
            loadedState = nil
        }

        var initial: ShieldState
        if let loaded = loadedState {
            initial = loaded
            if !initial.hasActiveBlock(at: Date()) {
                initial.config = baseConfiguration
            }
        } else {
            initial = ShieldState(config: baseConfiguration)
            initial.dailyUsageDate = calendar.startOfDay(for: Date())
            initial.integrityAnchor = IntegrityAnchor(
                sequence: 1,
                wallTime: Date(),
                localWallTime: Date(),
                monotonicSeconds: MonotonicClock.seconds()
            )
        }

        self.state = initial
        self.configuration = state.config
        self.timeAuthority = TimeAuthority(
            tolerance: state.config.clockToleranceSeconds,
            endpoints: state.config.timeServerURLs
        )

        self.publicState = Self.makePublicState(
            from: state,
            tamper: false,
            now: Date(),
            policyError: nil,
            stateError: nil
        )

        self.startEngine()

        self.deviceActivityBridge.startMonitoring(apps: profile.monitoredApps) { [weak self] bundleID, duration in
            guard let self,
                  let app = self.profile.monitoredApps.first(where: { $0.bundleIdentifier == bundleID }) else {
                return
            }
            Task { @MainActor in
                _ = try? await self.recordUsage(app: app, duration: duration)
            }
        }
    }

    public var status: ShieldPublicState {
        publicState
    }

    public var dailyTotalSeconds: Int {
        state.dailyUsageSeconds
    }

    public var cooldownEndsAt: Date? {
        state.cooldownEndsAt
    }

    // MARK: - Control del motor

    public func startEngine() {
        stopEngine()

        engineTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await self?.prepare()
                } catch {
                    // El motor publica el error en el estado observable.
                }

                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    public func stopEngine() {
        engineTask?.cancel()
        engineTask = nil
        deviceActivityBridge.stop()
    }

    // MARK: - Preparación anti-bypass

    public func prepare() async throws {
        let localNow = Date()
        let monotonic = MonotonicClock.seconds()

        let trusted = await timeAuthority.trustedNow(
            localNow: localNow,
            monotonic: monotonic,
            anchor: state.integrityAnchor
        )

        lastTrustedNow = trusted.date
        lastTamperDetected = trusted.suspected

        if trusted.suspected {
            reconcileBlocksAfterTamper(
                trustedNow: trusted.date,
                monotonic: monotonic
            )
        }

        let now = trusted.date
        let dayStart = calendar.startOfDay(for: now)

        if state.dailyUsageDate != dayStart {
            state.dailyUsageDate = dayStart
            state.dailyUsageSeconds = 0
            state.sessionSeconds.removeAll()
            state.triggeredDay = nil
        }

        let expiredRemoved = state.blocks.removeAll { $0.endsAt <= now }
        let dailyBlockActive = isDailyBlockActive(now: now)

        if let cooldownEndsAt = state.cooldownEndsAt, now >= cooldownEndsAt, !dailyBlockActive {
            state.cooldownStartedAt = nil
            state.cooldownEndsAt = nil
            state.consumedBeforeBlock = 0
            _ = expiredRemoved // Cambios ya registrados.
        }

        if isSleepTime(now) {
            _ = activateSleepBlock(now: now)
        }

        let limitSeconds = state.config.dailyLimitMinutes * 60
        if state.triggeredDay != dayStart,
           !isDailyBlockActive(now: now),
           state.dailyUsageSeconds >= limitSeconds {
            startDailyExhaustion(now: now)
        }

        await persistState(trustedNow: now, localNow: localNow, monotonic: monotonic)
    }

    // MARK: - Registro de uso

    public func recordUsage(
        app: AppProfile,
        duration: TimeInterval
    ) async throws -> UsageRecord {
        guard duration > 0 else {
            throw ShieldError.invalidUsageDuration
        }

        try await prepare()

        let now = lastTrustedNow ?? Date()

        guard isMonitored(app) else {
            return UsageRecord(
                app: app.name,
                registeredSeconds: 0,
                dailyTotalSeconds: state.dailyUsageSeconds,
                blocked: false,
                reason: nil,
                blockedUntil: nil,
                blockActivated: false
            )
        }

        if isSleepTime(now) {
            let end = activateSleepBlock(now: now)
            await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())

            return UsageRecord(
                app: app.name,
                registeredSeconds: 0,
                dailyTotalSeconds: state.dailyUsageSeconds,
                blocked: true,
                reason: BlockReason.sleepMode.rawValue,
                blockedUntil: end,
                blockActivated: true
            )
        }

        if let block = applicableBlock(for: app, now: now) {
            let reason = isDailyBlockActive(now: now) ? BlockReason.dailyExhaustion : block.reason
            await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())

            return UsageRecord(
                app: app.name,
                registeredSeconds: 0,
                dailyTotalSeconds: state.dailyUsageSeconds,
                blocked: true,
                reason: reason.rawValue,
                blockedUntil: block.endsAt,
                blockActivated: false
            )
        }

        let limitSeconds = state.config.dailyLimitMinutes * 60
        let dayStart = calendar.startOfDay(for: now)

        if state.triggeredDay == dayStart {
            await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())

            return UsageRecord(
                app: app.name,
                registeredSeconds: 0,
                dailyTotalSeconds: state.dailyUsageSeconds,
                blocked: true,
                reason: BlockReason.dailyExhaustion.rawValue,
                blockedUntil: state.cooldownEndsAt,
                blockActivated: false
            )
        }

        let registered = Int(duration)
        state.dailyUsageSeconds += registered
        state.sessionSeconds[app.bundleIdentifier, default: 0] += registered

        var justBlocked = false

        if state.dailyUsageSeconds >= limitSeconds,
           state.triggeredDay != dayStart,
           !isDailyBlockActive(now: now) {
            startDailyExhaustion(now: now)
            justBlocked = true
        }

        await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())

        return UsageRecord(
            app: app.name,
            registeredSeconds: registered,
            dailyTotalSeconds: state.dailyUsageSeconds,
            blocked: isDailyBlockActive(now: now),
            reason: justBlocked ? BlockReason.dailyExhaustion.rawValue : nil,
            blockedUntil: justBlocked ? state.cooldownEndsAt : nil,
            blockActivated: justBlocked
        )
    }

    // MARK: - Apertura de app

    public func canOpenApp(_ app: AppProfile) async throws -> AppAccessDecision {
        try await prepare()
        let now = lastTrustedNow ?? Date()

        guard isMonitored(app) else {
            return AppAccessDecision(
                allowed: true,
                app: app.name,
                reason: nil,
                blocksUntil: nil,
                shield: nil,
                currentSessionSeconds: state.sessionSeconds[app.bundleIdentifier] ?? 0,
                sessionLimitMinutes: state.config.sessionLimitMinutes
            )
        }

        if isSleepTime(now) {
            let end = activateSleepBlock(now: now)
            await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())

            let payload = buildPayload(
                app: app,
                usedSeconds: state.dailyUsageSeconds,
                blocksUntil: end,
                now: now,
                sanction: BlockReason.sleepMode
            )

            return AppAccessDecision(
                allowed: false,
                app: app.name,
                reason: BlockReason.sleepMode.rawValue,
                blocksUntil: end,
                shield: payload,
                currentSessionSeconds: state.sessionSeconds[app.bundleIdentifier] ?? 0,
                sessionLimitMinutes: state.config.sessionLimitMinutes
            )
        }

        if let block = applicableBlock(for: app, now: now) {
            let reason = isDailyBlockActive(now: now) ? BlockReason.dailyExhaustion : block.reason
            let usedSeconds = reason == .dailyExhaustion
                ? state.consumedBeforeBlock
                : state.dailyUsageSeconds

            await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())

            let payload = buildPayload(
                app: app,
                usedSeconds: usedSeconds,
                blocksUntil: block.endsAt,
                now: now,
                sanction: reason
            )

            return AppAccessDecision(
                allowed: false,
                app: app.name,
                reason: reason.rawValue,
                blocksUntil: block.endsAt,
                shield: payload,
                currentSessionSeconds: state.sessionSeconds[app.bundleIdentifier] ?? 0,
                sessionLimitMinutes: state.config.sessionLimitMinutes
            )
        }

        return AppAccessDecision(
            allowed: true,
            app: app.name,
            reason: nil,
            blocksUntil: nil,
            shield: nil,
            currentSessionSeconds: state.sessionSeconds[app.bundleIdentifier] ?? 0,
            sessionLimitMinutes: state.config.sessionLimitMinutes
        )
    }

    // MARK: - Bloqueos

    public func startCoolingPause(for app: AppProfile) async throws {
        guard isMonitored(app) else {
            throw ShieldError.invalidConfiguration
        }

        try await prepare()
        let now = lastTrustedNow ?? Date()
        let end = now.addingTimeInterval(state.config.coolingPauseDuration)

        let block = ShieldBlock(
            id: "pausa:\(app.id)",
            reason: .coolingPause,
            scope: .app,
            appName: app.name,
            bundleIdentifiers: [app.bundleIdentifier],
            activatedAt: now,
            endsAt: end,
            duration: state.config.coolingPauseDuration,
            consumedBeforeBlock: state.dailyUsageSeconds,
            activatedMonotonic: MonotonicClock.seconds()
        )

        state.blocks.removeAll { $0.id == block.id }
        state.blocks.append(block)

        await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())
    }

    public func activateSleepModeNow() async throws {
        try await prepare()
        let now = lastTrustedNow ?? Date()
        _ = activateSleepBlock(now: now)
        await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())
    }

    public func deactivateAll() async throws {
        guard !hasAnyActiveBlock() else {
            throw ShieldError.activeBlockPreventsChange
        }

        state.blocks.removeAll()
        state.cooldownStartedAt = nil
        state.cooldownEndsAt = nil
        state.consumedBeforeBlock = 0

        let now = lastTrustedNow ?? Date()
        await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())
    }

    // MARK: - Configuración y contadores

    public func updateConfig(_ newConfiguration: ShieldConfiguration) async throws {
        try Self.validateConfiguration(newConfiguration)

        try await prepare()

        guard !hasAnyActiveBlock() else {
            throw ShieldError.activeBlockPreventsChange
        }

        configuration = newConfiguration
        state.config = newConfiguration
        timeAuthority = TimeAuthority(
            tolerance: newConfiguration.clockToleranceSeconds,
            endpoints: newConfiguration.timeServerURLs
        )

        let now = lastTrustedNow ?? Date()
        let limitSeconds = newConfiguration.dailyLimitMinutes * 60
        let dayStart = calendar.startOfDay(for: now)

        if state.dailyUsageSeconds >= limitSeconds,
           state.triggeredDay != dayStart,
           !isDailyBlockActive(now: now) {
            startDailyExhaustion(now: now)
        }

        await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())
    }

    public func resetCounters() async throws {
        try await prepare()

        guard !hasAnyActiveBlock() else {
            throw ShieldError.activeBlockPreventsChange
        }

        let now = lastTrustedNow ?? Date()
        let dayStart = calendar.startOfDay(for: now)

        state.dailyUsageSeconds = 0
        state.sessionSeconds.removeAll()
        state.dailyUsageDate = dayStart
        state.triggeredDay = nil
        state.consumedBeforeBlock = 0
        state.cooldownStartedAt = nil
        state.cooldownEndsAt = nil

        await persistState(trustedNow: now, localNow: Date(), monotonic: MonotonicClock.seconds())
    }

    // MARK: - Persistencia y política

    private func persistState(
        trustedNow: Date,
        localNow: Date,
        monotonic: Double
    ) async {
        lastTrustedNow = trustedNow

        state.integrityAnchor = IntegrityAnchor(
            sequence: (state.integrityAnchor?.sequence ?? 0) + 1,
            wallTime: trustedNow,
            localWallTime: localNow,
            monotonicSeconds: monotonic
        )

        do {
            try storage.save(state)
            lastStateError = nil
        } catch {
            lastStateError = error.localizedDescription
        }

        let desired = Set(
            state.blocks
                .filter { $0.endsAt > trustedNow }
                .flatMap { $0.bundleIdentifiers }
        )

        let allowed = Set(monitoredBundleIdentifiers())

        do {
            try await policy.syncDesiredBlockedBundleIdentifiers(desired, within: allowed)
            lastPolicyError = nil
        } catch {
            lastPolicyError = error.localizedDescription
        }

        publish()
    }

    private func publish() {
        let now = lastTrustedNow ?? Date()
        publicState = Self.makePublicState(
            from: state,
            tamper: lastTamperDetected,
            now: now,
            policyError: lastPolicyError,
            stateError: lastStateError
        )

        NotificationCenter.default.post(
            name: Self.stateDidChangeNotification,
            object: self,
            userInfo: ["state": publicState]
        )
    }

    // MARK: - Anti-bypass temporal

    private func reconcileBlocksAfterTamper(
        trustedNow: Date,
        monotonic: Double
    ) {
        var changed = false
        var remaining: [ShieldBlock] = []

        for block in state.blocks {
            if let blockMonotonic = block.activatedMonotonic {
                let elapsed = max(0, monotonic - blockMonotonic)

                if elapsed >= block.duration {
                    changed = true
                    continue
                }

                var candidate = block
                let remainingDuration = max(0, block.duration - elapsed)
                let conservativeEnd = candidate.activatedAt.addingTimeInterval(remainingDuration)
                let projectedEnd = trustedNow.addingTimeInterval(remainingDuration)

                if candidate.endsAt <= trustedNow || conservativeEnd > candidate.endsAt || projectedEnd > candidate.endsAt {
                    candidate.endsAt = max(conservativeEnd, projectedEnd)
                    changed = true
                }

                remaining.append(candidate)
            } else {
                if block.endsAt > trustedNow {
                    remaining.append(block)
                } else {
                    changed = true
                }
            }
        }

        if changed {
            state.blocks = remaining
        }

        if let cooldownEndsAt = state.cooldownEndsAt, cooldownEndsAt <= trustedNow {
            state.cooldownStartedAt = nil
            state.cooldownEndsAt = nil
            state.consumedBeforeBlock = 0
        }
    }

    // MARK: - Bloqueos internos

    private func startDailyExhaustion(now: Date) {
        let dayStart = calendar.startOfDay(for: now)
        let end: Date

        switch state.config.dailyExhaustionPolicy {
        case .untilMidnight:
            guard let midnight = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
                return
            }
            end = midnight
        case .fixed(let duration):
            end = now.addingTimeInterval(max(duration, 3600))
        }

        let duration = max(0, end.timeIntervalSince(now))
        let block = ShieldBlock(
            id: "daily:\(Int(now.timeIntervalSinceReferenceDate))",
            reason: .dailyExhaustion,
            scope: .global,
            appName: nil,
            bundleIdentifiers: monitoredBundleIdentifiers(),
            activatedAt: now,
            endsAt: end,
            duration: duration,
            consumedBeforeBlock: state.dailyUsageSeconds,
            activatedMonotonic: MonotonicClock.seconds()
        )

        state.blocks.removeAll { $0.reason == .dailyExhaustion }
        state.blocks.append(block)

        state.triggeredDay = dayStart
        state.cooldownStartedAt = now
        state.cooldownEndsAt = end
        state.consumedBeforeBlock = state.dailyUsageSeconds
    }

    private func activateSleepBlock(now: Date) -> Date? {
        guard isSleepTime(now) else {
            return nil
        }

        let end = nextWakeTime(from: now)
        let duration = max(0, end.timeIntervalSince(now))

        if let existing = state.blocks.first(where: { $0.reason == .sleepMode }) {
            if existing.endsAt != end {
                state.blocks.removeAll { $0.reason == .sleepMode }
                state.blocks.append(
                    ShieldBlock(
                        id: "sleep:\(Int(end.timeIntervalSinceReferenceDate))",
                        reason: .sleepMode,
                        scope: .global,
                        appName: nil,
                        bundleIdentifiers: monitoredBundleIdentifiers(),
                        activatedAt: now,
                        endsAt: end,
                        duration: duration,
                        consumedBeforeBlock: state.dailyUsageSeconds,
                        activatedMonotonic: MonotonicClock.seconds()
                    )
                )
            }
            return end
        }

        state.blocks.append(
            ShieldBlock(
                id: "sleep:\(Int(end.timeIntervalSinceReferenceDate))",
                reason: .sleepMode,
                scope: .global,
                appName: nil,
                bundleIdentifiers: monitoredBundleIdentifiers(),
                activatedAt: now,
                endsAt: end,
                duration: duration,
                consumedBeforeBlock: state.dailyUsageSeconds,
                activatedMonotonic: MonotonicClock.seconds()
            )
        )

        return end
    }

    // MARK: - Consultas de estado

    private func hasAnyActiveBlock() -> Bool {
        let now = lastTrustedNow ?? Date()
        return state.blocks.contains { $0.endsAt > now }
    }

    private func isDailyBlockActive(now: Date) -> Bool {
        state.blocks.contains { block in
            block.reason == .dailyExhaustion && block.endsAt > now
        }
    }

    private func applicableBlock(for app: AppProfile, now: Date) -> ShieldBlock? {
        let applicable = state.blocks.filter { block in
            block.endsAt > now && (
                block.scope == .global ||
                block.bundleIdentifiers.contains(app.bundleIdentifier)
            )
        }

        return applicable.max { $0.endsAt < $1.endsAt }
    }

    private func isMonitored(_ app: AppProfile) -> Bool {
        guard app.isDistractor, !app.isWhitelisted else {
            return false
        }

        let monitoredBundleIDs = Set(
            profile.monitoredApps
                .filter { $0.isDistractor && !$0.isWhitelisted }
                .map { $0.bundleIdentifier.lowercased() }
        )

        if monitoredBundleIDs.isEmpty {
            return true
        }

        return monitoredBundleIDs.contains(app.bundleIdentifier.lowercased())
    }

    private func monitoredBundleIdentifiers() -> [String] {
        profile.monitoredApps
            .filter { $0.isDistractor && !$0.isWhitelisted }
            .map { $0.bundleIdentifier }
    }

    // MARK: - Horario de sueño

    private func isSleepTime(_ date: Date) -> Bool {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let currentMinutes = (components.hour ?? 23) * 60 + (components.minute ?? 0)
        let sleepMinutes = profile.sleepHour * 60 + profile.sleepMinute
        let wakeMinutes = profile.wakeHour * 60 + profile.wakeMinute

        if sleepMinutes < wakeMinutes {
            return currentMinutes >= sleepMinutes && currentMinutes < wakeMinutes
        }

        return currentMinutes >= sleepMinutes || currentMinutes < wakeMinutes
    }

    private func nextWakeTime(from date: Date) -> Date {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        var wakeComponents = DateComponents(
            hour: profile.wakeHour,
            minute: profile.wakeMinute,
            second: 0
        )

        var candidate = components.merging(wakeComponents, resolvingWithStrategy: .preferStartDate)
        candidate = calendar.date(from: candidate) ?? date

        if candidate <= date {
            candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? date.addingTimeInterval(86_400)
        }

        return candidate
    }

    // MARK: - Payload

    private func buildPayload(
        app: AppProfile,
        usedSeconds: Int,
        blocksUntil: Date,
        now: Date,
        sanction: BlockReason
    ) -> ShieldPayload {
        ShieldPayload(
            appName: app.name,
            usedSeconds: usedSeconds,
            blocksUntil: blocksUntil,
            now: now,
            sanction: sanction.rawValue,
            dailyLimitSeconds: state.config.dailyLimitMinutes * 60
        )
    }

    // MARK: - Estado público

    private static func makePublicState(
        from state: ShieldState,
        tamper: Bool,
        now: Date,
        policyError: String?,
        stateError: String?
    ) -> ShieldPublicState {
        let activeBlocks = state.blocks
            .filter { $0.endsAt > now }
            .sorted { $0.endsAt < $1.endsAt }

        let globalBlocks = activeBlocks.filter { $0.scope == .global }
        let latestGlobalBlock = globalBlocks.max { $0.endsAt < $1.endsAt }

        let penaltyEndsAt: Date?
        if let cooldownEndsAt = state.cooldownEndsAt, cooldownEndsAt > now {
            penaltyEndsAt = cooldownEndsAt
        } else if let latestGlobalBlock {
            penaltyEndsAt = latestGlobalBlock.endsAt
        } else {
            penaltyEndsAt = nil
        }

        return ShieldPublicState(
            blocked: !activeBlocks.isEmpty,
            dailyLimitMinutes: state.config.dailyLimitMinutes,
            dailyUsageSeconds: state.dailyUsageSeconds,
            penaltyEndsAt: penaltyEndsAt,
            activeBlocks: activeBlocks,
            timeTamperDetected: tamper,
            policyError: policyError,
            stateError: stateError
        )
    }

    // MARK: - Validación de configuración

    private static func validateConfiguration(_ configuration: ShieldConfiguration) throws {
        guard configuration.dailyLimitMinutes > 0 else {
            throw ShieldError.invalidConfiguration
        }

        guard configuration.coolingPauseDuration == 3600 else {
            throw ShieldError.invalidConfiguration
        }

        guard configuration.sessionLimitMinutes > 0 else {
            throw ShieldError.invalidConfiguration
        }

        guard configuration.clockToleranceSeconds > 0 else {
            throw ShieldError.invalidConfiguration
        }

        if case .fixed(let duration) = configuration.dailyExhaustionPolicy {
            guard duration >= 3600 else {
                throw ShieldError.invalidConfiguration
            }
        }
    }
}

extension ShieldState {
    func hasActiveBlock(at now: Date) -> Bool {
        blocks.contains { $0.endsAt > now }
    }
}
