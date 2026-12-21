# ROADMAP — Music App iOS

App SwiftUI para **iOS 16.0 o superior**, pensada para un **iPhone 8 con iOS 16.7.16** y distribuida como `.ipa` sin firma que se instala con AltStore Classic.

La app se compila **solo en GitHub Actions** (runner `macos-15`, Xcode 16.4, XcodeGen 2.49.1). En este repo **no hay compilador local**: cada fase se considera terminada únicamente cuando el workflow `Build unsigned IPA` termina en verde y el artefacto se prueba en el iPhone.

El servidor es **Music-App** (repositorio privado, app de escritorio en Python). El contrato HTTP que consume esta app está en `docs/api/API-v1.md` de ese repositorio privado: **no se copia acá** para no duplicar la fuente de verdad ni exponer detalles internos en un repo público.

## Cómo leer cada fase

Cada fase indica:

- **Objetivo:** para qué sirve.
- **Entregables:** qué se agrega en la app (y qué documentación se actualiza).
- **Criterio de «terminado»:** qué tiene que pasar para darla por cerrada.
- **Qué pruebo yo en el iPhone:** prueba manual mínima en el dispositivo real.
- **Qué necesita del servidor:** endpoints o capacidades del contrato `docs/api/API-v1.md` del repo privado `Music-App`.

---

## Fase 1 — Reproductor mínimo por URL (hecha)

### Objetivo

Tener una base instalable y confiable: compilar sin Mac local, generar un `.ipa` sin firma en Actions, instalarlo en el iPhone y reproducir una URL de audio de la biblioteca del PC a través de Tailscale, con audio en segundo plano y controles en la pantalla de bloqueo.

### Entregables

- Proyecto SwiftUI descrito en `project.yml` (XcodeGen); el `.xcodeproj` no se versiona.
- Pantalla única con campo para pegar una URL, botón **Reproducir / Pausar** y estado visible (listo, cargando, reproduciendo, en pausa, error).
- Reproductor con `AVPlayer` + `ObservableObject`/`@StateObject`, sin URLs fijas en el código.
- `AVAudioSession` en categoría `.playback` y `UIBackgroundModes` con `audio`.
- `MPRemoteCommandCenter` (play/pausa) y `MPNowPlayingInfoCenter` con metadatos básicos.
- `NSAllowsArbitraryLoads` temporal para permitir `http` por Tailscale.
- Workflow `.github/workflows/build-ipa.yml`: `macos-15`, Xcode 16.4, XcodeGen 2.49.1, build sin firma y artefacto `MusicApp-unsigned` (retención de 14 días).
- Documentación: `README.md`, `docs/ESTADO.md`, `docs/INSTALAR.md` y este roadmap.

### Criterio de «terminado»

- El workflow de Actions termina en verde y produce `MusicApp-unsigned` con `MusicApp.ipa` adentro.
- El `.ipa` se instala en el iPhone 8 con iOS 16.7.16 mediante AltStore Classic y AltServer en la PC.
- La app reproduce una URL de audio pegada manualmente, sigue sonando con la pantalla bloqueada o la app en segundo plano, y los controles de play/pausa de la pantalla de bloqueo funcionan.
- La reproducción llega al servidor de Music-App por Tailscale.

### Qué pruebo yo en el iPhone

1. Descargar el artefacto del último run verde e instalarlo/actualizarlo con AltStore.
2. Pegar una URL de audio válida del servidor, tocar **Reproducir** y escuchar.
3. Bloquear el iPhone y confirmar que el audio sigue y que aparecen los controles en la pantalla de bloqueo.
4. Pausar y reanudar desde la pantalla de bloqueo; volver a la app y confirmar el estado.

### Qué necesita del servidor

- La ruta legacy existente `GET/HEAD /audio/<ruta-relativa>?token=<token>`, con soporte de `Range`, ya documentada como «Existe hoy» en el contrato del repo privado.
- El servidor de Music-App encendido en la PC y accesible por Tailscale. No requiere todavía nada de `/api/v1/`.

---

## Fase 2 — Biblioteca por streaming

### Objetivo

Pasar de pegar una URL a usar la app como cliente de la biblioteca: configurar la conexión con dirección y token, ver biblioteca y listas, y reproducir en streaming con cola y modo aleatorio.

### Entregables

- **Conexión:** pantalla de ajustes para dirección base del servidor y token; guardado seguro del token en **Keychain**; prueba de conexión con `ping`/`info`; estados claro de conectado, sin conexión, token inválido y servidor incompatible.
- **Cliente HTTP `/api/v1`:** pedidos con `Authorization: Bearer`, manejo del formato JSON de errores, paginación estable y cancelación de pedidos en curso.
- **Biblioteca:** listado paginado con búsqueda y filtros básicos (texto, género, artista, favoritos), portada con placeholder y detalle de tema.
- **Listas:** ver listas propias y sus temas en el orden del servidor (solo lectura en esta fase).
- **Reproductor:** cola de reproducción, siguiente/anterior, modo aleatorio y repetir; metadatos reales en pantalla y en pantalla de bloqueo (título, artista, portada); seek; reproducción en segundo plano.
- **Documentación:** actualizar `docs/ESTADO.md` y este roadmap con lo efectivamente implementado.

### Criterio de «terminado»

- Run verde de Actions con el artefacto actualizado.
- Con el servidor implementando la Fase 2 del contrato, la app se conecta por Tailscale, lista la biblioteca paginada, abre una lista propia en su orden y reproduce audio por ID.
- La cola, el modo aleatorio, el audio en segundo plano y los controles de pantalla de bloqueo funcionan con metadatos del tema.
- Errores de red, token inválido y servidor apagado se muestran con mensaje comprensible sin cerrar la app.
- El token no queda escrito en logs, URLs ni archivos del repo público.

### Qué pruebo yo en el iPhone

1. Configurar dirección y token, guardar y cerrar/abrir la app para confirmar que la sesión persiste.
2. Recorrer la biblioteca, buscar un tema con acentos y probar al menos un filtro.
3. Abrir una lista y verificar que el orden coincide con el de la PC.
4. Reproducir un tema, armar una cola, saltar entre temas y activar aleatorio.
5. Bloquear el iPhone y confirmar audio, carátula, título/artista y controles.
6. Probar token incorrecto y servidor apagado para ver los mensajes de error.

### Qué necesita del servidor

Implementar la **Fase 2** del contrato `docs/api/API-v1.md` del repo privado `Music-App`, en particular: `ping`/`info`, listado y detalle de temas, audio por ID con `Range`/`HEAD`, portada, letra si está disponible y lectura de listas propias con sus ítems. Las rutas legacy de `/audio` y `/listas/<id>.m3u` deben seguir funcionando sin cambios para VLC.

---

## Fase 3 — Sin conexión y sincronización

### Objetivo

Poder escuchar música descargada sin red y mantener la biblioteca y las listas sincronizadas entre la PC y el iPhone, sin pisar cambios hechos en la PC.

### Entregables

- **Descargas en segundo plano:** descarga de audio con `URLSession` en configuración background; una descarga por tema, reanudable cuando el sistema lo permita; progreso y reintento.
- **Estado por tema:** no descargado, descargando, descargado, error, desactualizado y eliminado; tamaño en disco y opción de borrar una descarga o limpiar caché.
- **Catálogo local:** base local (Core Data, SQLite o archivos de metadatos; **no SwiftData**, que es de iOS 17) con IDs opacos, metadatos, revisión/ETag y ruta del archivo local. El reproductor usa el archivo local si existe y, si no, hace streaming.
- **Sincronización de listas:** lectura incremental de cambios desde la última revisión; crear, renombrar, borrar, agregar, quitar y reordenar listas; cola de cambios offline; manejo de conflictos (`412` con estado actual, resincronización completa ante cursor vencido `410`).
- **Sincronización de biblioteca:** detectar temas nuevos, cambios de metadatos/revisión y bajas; marcar descargas desactualizadas cuando cambia el ETag/revisión.
- **Documentación:** actualizar `docs/ESTADO.md` y el roadmap.

### Criterio de «terminado»

- Run verde de Actions con el artefacto actualizado.
- Un tema descargado se reproduce en modo avión sin red; al volver la red se sincronizan metadatos y listas sin duplicados.
- Las descargas en segundo plano reportan estado correctamente dentro de las limitaciones de iOS y sobreviven la suspensión de la app cuando el sistema lo permite.
- Un cambio de lista hecho en el iPhone se ve en la PC; un cambio hecho en la PC se refleja en el iPhone; si hay conflicto, la app lo informa y no pisa cambios en silencio.
- Borrar una descarga libera espacio y no borra el tema de la biblioteca del servidor.

### Qué pruebo yo en el iPhone

1. Descargar un tema o una lista completa y ver el estado individual de cada tema.
2. Poner el iPhone en modo avión y reproducir lo descargado, incluyendo pantalla bloqueada.
3. Iniciar una descarga y bloquear el iPhone o cambiar de app; confirmar que el estado se actualiza al volver.
4. Editar una lista en el iPhone sin red y luego reconectar para verla reflejada en la PC.
5. Editar la misma lista en la PC y en el iPhone para forzar un conflicto y ver el aviso.
6. Quitar la red a mitad de una sincronización y confirmar que no quedan datos duplicados.

### Qué necesita del servidor

Implementar la **Fase 3** del contrato `docs/api/API-v1.md` del repo privado `Music-App`: revisiones de biblioteca/temas/listas, feed de cambios con cursor y retención definida, endpoints de escritura de listas con `If-Match`, y que las ediciones hechas desde la PC también generen revisión y cambios. Las descargas del celular usan el endpoint de audio por ID ya previsto en Fase 2.

---

## Fase 4 — Buscar y descargar música nueva desde el celular

### Objetivo

Encontrar temas o álbumes que todavía no están en la biblioteca y encolarlos para que el PC los descargue, eligiendo por ejemplo una lista de destino.

### Entregables

- **Búsqueda de temas:** campo de búsqueda, indicador de carga, cancelar y lista de resultados con carátula/duración; distinguir claramente la búsqueda local de la búsqueda externa.
- **Búsqueda de álbumes:** resultados de iTunes con país configurable; ver tracklist del álbum y elegir temas individuales o el álbum completo.
- **Encolar descargas:** `POST /downloads` con uno o varios temas y lista destino opcional; mensajes para `queued`, `already_queued`, `already_in_library` y duplicados detectados al terminar.
- **Cola y progreso:** pantalla de descargas con estados, porcentaje, velocidad y ETA; sondeo periódico mientras haya trabajos activos; cancelar trabajos y reintentar los que fallaron según lo permita el contrato.
- **Estados en la app:** tema en cola/descargando disponible en biblioteca; al terminar, aparece en biblioteca y en la lista destino.
- **Documentación:** actualizar `docs/ESTADO.md` y el roadmap.

### Criterio de «terminado»

- Run verde de Actions con el artefacto actualizado.
- Desde el iPhone se busca un tema y un álbum a través de la PC, se encola una descarga y se ve el progreso hasta completarse.
- Al terminar, el tema aparece en la biblioteca y en la lista destino sin recargar toda la app.
- Cancelar una descarga en cola o en curso funciona y no borra archivos ya existentes.
- Errores de búsqueda lenta, `yt-dlp`/iTunes no disponibles y fallos de descarga se muestran con mensajes claros.

### Qué pruebo yo en el iPhone

1. Buscar un tema conocido y confirmar que aparece la lista de resultados.
2. Buscar un álbum, abrir su tracklist y descargar un tema individual a una lista.
3. Encolar un álbum completo y mirar la cola con progreso/velocidad/ETA.
4. Intentar bajar un tema que ya está en la biblioteca y ver el aviso de duplicado.
5. Cancelar una descarga en curso y confirmar que la biblioteca no se daña.
6. Reproducir el tema recién descargado desde la biblioteca.

### Qué necesita del servidor

Implementar la **Fase 4** del contrato `docs/api/API-v1.md` del repo privado `Music-App`: búsqueda de temas y álbumes, tracklist de álbum, creación y consulta de descargas, detalle y cancelación de trabajos, reutilizando la cola de descargas existente del PC. El PC debe tener `yt-dlp` y acceso a iTunes según la configuración del servidor.

---

## Fase 5 — Extras y perfiles por persona

### Objetivo

Agregar comodidades de uso diario (letras, temporizador de sueño, normalización de volumen) y permitir que varias personas usen el servidor con perfiles y tokens propios.

### Entregables

- **Letras:** pantalla de letra del tema actual usando el `.lrc` del servidor; si el archivo tiene tiempos, resaltado o desplazamiento sincronizado; aviso claro cuando el tema no tiene letra.
- **Temporizador de sueño:** opciones de 15/30/45/60 minutos o fin del tema actual; detiene la reproducción aunque la app esté en segundo plano; recordar la última opción si se desea.
- **Normalización de volumen:** opción activable para emparejar el volumen entre temas (loudness), con indicación visual cuando está activa; definir si el cálculo se hace en la PC o en el dispositivo según el contrato.
- **Perfiles por persona:** selección de perfil/token por dispositivo, guardado en Keychain; listas y descargas visibles según el perfil; manejo de token revocado o perfil deshabilitado; pantalla de ajustes de cuenta/perfil.
- **Ajustes generales:** servidor, perfil, almacenamiento, temporizador y normalización en un solo lugar.
- **Documentación:** actualizar `docs/ESTADO.md`, `docs/INSTALAR.md` y el roadmap.

### Criterio de «terminado»

- Run verde de Actions con el artefacto actualizado.
- La letra se muestra y, si está sincronizada, acompaña la reproducción en segundo plano.
- El temporizador detiene el audio a la hora elegida con la pantalla bloqueada.
- La normalización se percibe al cambiar entre temas con niveles muy distintos y se puede desactivar.
- Dos perfiles distintos ven solo lo que les corresponde según el contrato; un token revocado deja de funcionar con mensaje claro.
- La app sigue funcionando en iOS 16 sin usar APIs de iOS 17 o superiores.

### Qué pruebo yo en el iPhone

1. Abrir un tema con `.lrc` y ver la letra; probar uno sin letra.
2. Activar el temporizador a 1 minuto, bloquear el iPhone y confirmar que se detiene solo.
3. Activar/desactivar normalización con dos temas de volumen muy diferente.
4. Cambiar de perfil y verificar que las listas y descargas corresponden al perfil elegido.
5. Revocar un token en la PC y confirmar que el iPhone pide reautenticarse.

### Qué necesita del servidor

Implementar la **Fase 5** del contrato `docs/api/API-v1.md` del repo privado `Music-App`: perfiles, tokens por perfil/dispositivo (guardados de forma segura), propiedad de listas y descargas, permisos por rol y revocación. La letra `.lrc` ya está prevista desde la Fase 2; la normalización de volumen requiere definir si el servidor expone ganancias por tema o si se calcula localmente.
