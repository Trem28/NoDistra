# NoDistra  Focus & Digital Wellbeing for iOS

**NoDistra** es una aplicación nativa para iOS enfocada en la reducción de distracciones, gestión del tiempo en pantalla y automatización de hábitos de enfoque. Utiliza las APIs modernas de Apple (**Screen Time**, **FamilyControls** y **ManagedSettings**) para aplicar bloqueos estrictos de aplicaciones y evaluar patrones de uso con un enfoque de privacidad total.

---

##  CARACTERISTICAS PRINCIPALES

* **Bloqueo Estricto de Aplicaciones:** Restricción automatizada de aplicaciones seleccionadas durante sesiones de enfoque mediante `ManagedSettings`.
* **Monitoreo en Segundo Plano:** Seguimiento distribuido de intervalos de uso y límites configurados a través de `DeviceActivityMonitor`.
* **Escudo Personalizado:** Interfaz adaptada al intentar acceder a aplicaciones restringidas mediante `ShieldConfiguration`.
* **Reportes Visuales:** Renderizado de métricas y reportes de progreso semanal con `DeviceActivityReport`.
* **Privacidad Local:** Almacenamiento y persistencia en el dispositivo a través de `App Groups` y `StorageManager`. Los datos de uso jamás salen del teléfono.

---

## ESTRUCTURA DEL PROYECTO

El proyecto está organizado de forma modular separando la aplicación principal, la capa de lógica compartida y las extensiones del sistema de iOS: