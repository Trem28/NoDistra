import SwiftUI
import FamilyControls
 
// MARK: - Vista de configuración inicial
struct OnboardingView: View {
 
    // MARK: - Callback al finalizar
    var onComplete: () -> Void
 
    // MARK: - Estados del formulario
    @State private var currentStep: Int = 0
    @State private var sleepTime: Date = Calendar.current.date(
        bySettingHour: 23, minute: 0, second: 0, of: Date()
    ) ?? Date()
    @State private var wakeTime: Date = Calendar.current.date(
        bySettingHour: 7, minute: 0, second: 0, of: Date()
    ) ?? Date()
    @State private var dailyLimitMinutes: Int = 90
    @State private var activitySelection = FamilyActivitySelection()
    @State private var errorMessage: String?
    @State private var isShowingError: Bool = false
    @State private var isSaving: Bool = false
    @State private var navigateToDashboard: Bool = false
 
    // MARK: - Body
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundGradient
 
                VStack(spacing: 0) {
                    progressHeader
 
                    TabView(selection: $currentStep) {
                        welcomeAndScheduleStep
                            .tag(0)
                        limitStep
                            .tag(1)
                        appSelectionStep
                            .tag(2)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(.easeInOut(duration: 0.3), value: currentStep)
 
                    navigationControls
                }
            }
            .navigationBarHidden(true)
            .alert("Error", isPresented: $isShowingError) {
                Button("Entendido", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "Ocurrió un error inesperado.")
            }
            .navigationDestination(isPresented: $navigateToDashboard) {
                DashboardView()
            }
        }
    }
 
    // MARK: - Fondo
    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.07, green: 0.09, blue: 0.15),
                Color(red: 0.12, green: 0.16, blue: 0.25)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
 
    // MARK: - Cabecera con progreso
    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Paso \(currentStep + 1) de 3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
 
                Spacer()
 
                Image(systemName: "leaf.fill")
                    .foregroundStyle(.green)
            }
 
            ProgressView(value: Double(currentStep + 1), total: 3)
                .tint(.green)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }
 
    // MARK: - Paso 0: Bienvenida y horarios
    private var welcomeAndScheduleStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Configura tu descanso")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
 
                Text("Define tus horas de sueño y despertar. Durante la ventana de sueño, las apps de ocio quedarán bloqueadas para proteger tu descanso.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.8))
 
                scheduleCard(
                    title: "Hora de dormir",
                    subtitle: "Inicio del bloqueo nocturno",
                    selection: $sleepTime
                )
 
                scheduleCard(
                    title: "Hora de despertar",
                    subtitle: "Fin del bloqueo nocturno",
                    selection: $wakeTime
                )
 
                Text("WhatsApp y las llamadas de emergencia permanecen siempre operativos.")
                    .font(.footnote)
                    .foregroundStyle(.green)
                    .padding(.top, 8)
            }
            .padding(24)
        }
    }
 
    private func scheduleCard(
        title: String,
        subtitle: String,
        selection: Binding<Date>
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
 
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
 
            DatePicker(
                "",
                selection: selection,
                displayedComponents: .hourAndMinute
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(16)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
 
    // MARK: - Paso 1: Límite diario
    private var limitStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Tu límite diario")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
 
                Text("Indica cuántos minutos de uso de apps de ocio permites al día antes de activar la pausa de enfriamiento.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.8))
 
                VStack(spacing: 20) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(dailyLimitMinutes)")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .foregroundStyle(.green)
 
                        Text("min")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
 
                    Stepper(
                        "Ajustar límite",
                        value: $dailyLimitMinutes,
                        in: 15...480,
                        step: 15
                    )
                    .tint(.green)
                    .labelsHidden()
                    .frame(width: 180)
                }
                .frame(maxWidth: .infinity)
                .padding(32)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 20))
 
                Text("Recomendado: entre 60 y 120 minutos diarios.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(24)
        }
    }
 
    // MARK: - Paso 2: Selección de apps
    private var appSelectionStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Elige las apps a monitorear")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
 
                Text("Selecciona las aplicaciones de ocio que deseas limitar. WhatsApp nunca será bloqueado.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.8))
 
                FamilyActivityPicker(selection: $activitySelection)
                    .frame(minHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
 
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                    Text("Tus selecciones se guardan solo en este dispositivo.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(24)
        }
    }
 
    // MARK: - Controles de navegación
    private var navigationControls: some View {
        HStack(spacing: 16) {
            if currentStep > 0 {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        currentStep -= 1
                    }
                } label: {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("Atrás")
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
 
            Button {
                if currentStep < 2 {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        currentStep += 1
                    }
                } else {
                    finishOnboarding()
                }
            } label: {
                HStack {
                    Text(currentStep < 2 ? "Continuar" : "Finalizar")
                    Image(systemName: currentStep < 2 ? "chevron.right" : "checkmark")
                }
                .font(.headline)
                .foregroundStyle(.black)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(Color.green)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(isSaving)
            .opacity(isSaving ? 0.6 : 1.0)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }
 
    // MARK: - Finalización y validación
    private func finishOnboarding() {
        isSaving = true
 
        // Convertir horas seleccionadas a Date con solo hora/minuto
        let calendar = Calendar.current
        let sleepComponents = calendar.dateComponents([.hour, .minute], from: sleepTime)
        let wakeComponents = calendar.dateComponents([.hour, .minute], from: wakeTime)
 
        let normalizedSleep = calendar.date(
            bySettingHour: sleepComponents.hour ?? 23,
            minute: sleepComponents.minute ?? 0,
            second: 0,
            of: Date()
        ) ?? Date()
 
        let normalizedWake = calendar.date(
            bySettingHour: wakeComponents.hour ?? 7,
            minute: wakeComponents.minute ?? 0,
            second: 0,
            of: Date()
        ) ?? Date()
 
        let limit = dailyLimitMinutes
        let selection = activitySelection
 
        Task { @MainActor in
            do {
                // 1. Permiso de Screen Time (muestra el diálogo del sistema).
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
 
                // 2. Guardar el perfil con los tokens reales del picker.
                let profile = try UserProfile(
                    dailyLimitMinutes: limit,
                    sleepTime: normalizedSleep,
                    wakeTime: normalizedWake,
                    activitySelection: selection
                )
                try StorageManager.shared.saveUserProfile(profile)
                StorageManager.shared.setOnboardingCompleted(true)
 
                // 3. Programar el monitoreo y aplicar el estado actual.
                try MonitoringScheduler.start(profile: profile)
                BlockEngine.reevaluate()
 
                withAnimation(.easeInOut(duration: 0.3)) {
                    navigateToDashboard = true
                }
                onComplete()
            } catch let error as ModelError {
                presentError(error.localizedDescription)
            } catch let error as StorageError {
                presentError(error.localizedDescription)
            } catch {
                presentError(error.localizedDescription)
            }
            isSaving = false
        }
    }
 
    private func presentError(_ message: String) {
        errorMessage = message
        isShowingError = true
    }
}
 
// MARK: - Preview
#Preview {
    OnboardingView(onComplete: {})
}
