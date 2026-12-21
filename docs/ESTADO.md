# ESTADO — Music App iOS

**Actualizado:** 2026-12-20

**Fase actual:** Fase 1 completada y verificada en dispositivo. Fase 2 planificada en `docs/ROADMAP.md`.

**Repositorio:** público en GitHub (`music-app-ios`). El servidor vive en el repositorio **privado** `Music-App`; su contrato de API está en `docs/api/API-v1.md` de ese repo privado y **no se copia acá**.

## Estado real

### App y compilación

- Proyecto SwiftUI descrito en `project.yml` con **XcodeGen 2.49.1**; el `.xcodeproj` se genera en el runner y **no** se versiona.
- Deployment target **iOS 16.0**; probada en un **iPhone 8 con iOS 16.7.16**.
- El build corre **solo en GitHub Actions** con `.github/workflows/build-ipa.yml`:
  - runner `macos-15`;
  - Xcode **16.4** fijado con `xcode-select` y `DEVELOPER_DIR`;
  - `xcodebuild -sdk iphoneos -configuration Release` con firma deshabilitada;
  - empaquetado `Payload/MusicApp.app` → `MusicApp.ipa`;
  - artefacto `MusicApp-unsigned`, retención de 14 días.
- El workflow se dispara en cada push a `main` y también a mano con **Run workflow**.
- En este equipo **no hay Xcode ni compilador de Swift**: no se puede compilar ni correr la app localmente.

### Funcionalidad verificada

- Pantalla única con campo para pegar una URL de audio, botón **Reproducir / Pausar** y estado visible.
- Reproducción de una URL pegada usando `AVPlayer`, sin URLs fijas en el código.
- Audio en segundo plano (`AVAudioSession` categoría `.playback` y `UIBackgroundModes` con `audio`).
- Controles de play/pausa en la pantalla de bloqueo (`MPRemoteCommandCenter` y `MPNowPlayingInfoCenter`).
- Acceso al servidor de Music-App en la PC por **Tailscale**; `Info.plist` habilita `NSAllowsArbitraryLoads` temporalmente para permitir `http`.
- Instalación y uso reales en el iPhone 8 con iOS 16.7.16 mediante **AltStore Classic** y **AltServer** en la PC.

### Documentación

- `README.md`: descripción, compilación y bajada del artefacto.
- `docs/ROADMAP.md`: fases 1 a 5, criterios de terminado, pruebas en iPhone y necesidades del servidor.
- `docs/INSTALAR.md`: instalación, paso del `.ipa`, instalación con AltStore, renovación semanal y problemas de Tailscale.
- `docs/ESTADO.md`: este archivo.

### Pendiente inmediato

- Implementar en el servidor la **Fase 2** del contrato `docs/api/API-v1.md` del repo privado `Music-App`.
- Implementar en la app la **Fase 2** (conexión con dirección y token, biblioteca, listas y reproductor con cola y aleatorio) siguiendo el roadmap.
- Reemplazar `NSAllowsArbitraryLoads` por excepciones ATS concretas o pasar a HTTPS cuando se defina el esquema de red.

## Reglas de trabajo

1. **Sin compilador local:** todo cambio de código se valida con un run de **GitHub Actions**. La revisión local es solo estática.
2. **No afirmar que compila sin run verde:** no dar por bueno un cambio hasta ver el workflow `Build unsigned IPA` en verde y el artefacto generado.
3. **Cambios chicos:** un tema por commit, diffs acotados y fáciles de revisar. Evitar refactors grandes mezclados con funcionalidad nueva; si un cambio es riesgoso, partirlo.
4. **Probar en el dispositivo:** después de cada run verde, bajar el artefacto, instalarlo con AltStore y ejecutar la prueba manual indicada en el roadmap.
5. **Documentar el estado real:** actualizar `docs/ESTADO.md` y `docs/ROADMAP.md` cuando se completa una fase o cambia una decisión. No anotar como hecho algo que no pasó por el run verde y el iPhone.
6. **Repo público, sin datos sensibles:** nada de tokens, IPs, nombres de personas, rutas personales, nombres de usuario de Windows ni credenciales en código, docs, capturas, logs o commits. El token de la app va en **Keychain**, nunca en `UserDefaults`, URLs ni logs.
7. **Respetar iOS 16:** no subir el deployment target sin decisión explícita ni usar APIs de iOS 17+ sin fallback. Ver riesgos abajo.
8. **No romper la compatibilidad del servidor:** los endpoints legacy que usa VLC (`/audio/...` y `/listas/<id>.m3u`) no se tocan desde la app; la app nueva consume `/api/v1/` según el contrato.
9. **Tareas de solo documentación:** no mezclar cambios de código en commits de docs.

## Riesgos conocidos de iOS 16 y APIs a evitar

El SDK de Xcode 16.4 es más nuevo que el deployment target (iOS 16.0). El compilador **acepta** APIs de iOS 17+ si no se revisa la disponibilidad, y el error aparece recién en el dispositivo o al ejecutar. Antes de usar una API nueva, verificar que esté disponible desde **iOS 16.0**.

Evitar en particular APIs introducidas en **iOS 17**:

- **Observation:** `@Observable`, `@Bindable`, `withObservationTracking` (usar `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`).
- **SwiftData:** `@Model`, `ModelContainer`, `ModelContext` (usar Core Data, SQLite o archivos `Codable` + `FileManager`).
- **SwiftUI iOS 17+:** `ContentUnavailableView`, `.containerRelativeFrame`, `.scrollTargetBehavior`, `.scrollTargetLayout`, `.scrollPosition(id:)`, `.onChange(of:initial:_:)` con cierre de dos parámetros, `.inspector`, `.sensoryFeedback`, `.symbolEffect`, `PhaseAnimator`, `KeyframeAnimator`, `.onKeyPress` y `TipKit`.
- **Notificaciones y sistema:** APIs de `UserNotifications` o `AVFoundation` marcadas `@available(iOS 17.0, *)`; consultar siempre la disponibilidad en la documentación del SDK.
- Si alguna vez se necesita una API posterior a iOS 16, debe ir detrás de `if #available(iOS 16.0, ...)` con un camino alternativo para iOS 16 y probarse en el iPhone real.

Otros riesgos:

- **Sin compilación local:** errores de sintaxis, de firmas de APIs o de configuración de XcodeGen aparecen recién en el runner. No hay forma de detectarlos antes del run.
- **Swift 5.0 forzado:** `SWIFT_VERSION=5.0` evita el modo estricto de concurrencia de Swift 6, pero no garantiza que las APIs usadas existan en iOS 16.
- **Background downloads (Fase 3):** iOS decide cuándo ejecuta las tareas en segundo plano; no prometer descargas instantáneas ni tiempos exactos. Probar siempre en el iPhone real.
- **ATS permisivo:** `NSAllowsArbitraryLoads=true` es temporal y amplía la superficie de riesgo si la app se usa fuera de la red prevista. Reemplazar por excepciones concretas o HTTPS.
- **AltStore con cuenta gratuita:** las apps vencen a los **7 días** y hay límite de 3 apps activas; la renovación depende de AltServer en la misma WiFi. Ver `docs/INSTALAR.md`.
- **Tailscale:** la VPN puede colgarse; si la app no llega al servidor o falla una renovación, apagar y prender Tailscale (y para AltStore conviene usar la WiFi local).
- **Runner y Xcode fijados:** `macos-15` y Xcode 16.4 pueden rotar en GitHub; el log del workflow muestra la versión real usada.
- **Repositorio público:** cualquier archivo commiteado queda expuesto; revisar que no haya rutas locales, IPs ni tokens antes de cada push.

## Comandos útiles para retomar

```powershell
git status --short --branch
git log --oneline --decorate
git branch -a
git ls-files
```

Para seguir el run de Actions (con GitHub CLI):

```powershell
gh run list
gh run watch
```
