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

---

## Decisiones abiertas (para el dueño del proyecto)

Estas son las definiciones que conviene cerrar antes de avanzar con cada fase. Las decisiones técnicas del contrato del servidor están listadas en la sección 4 de `docs/api/API-v1.md` del repo privado; acá se resumen las que impactan directamente en la app iOS.

### Generales y de red

- ¿Se implementa primero la Fase 2 completa del servidor o se van habilitando endpoints a medida que la app los necesita? ¿Quién implementa el servidor y en qué orden?
- ¿La app se conecta siempre por Tailscale o también debe funcionar en la red local? ¿Se mantiene HTTP plano por Tailscale o se pasa a HTTPS antes de Fases 3–4?
- ¿La dirección del servidor se escribe a mano, se elige de una lista de servidores descubiertos o se carga con un QR? ¿Se recuerda la última dirección usada?
- ¿Se mantiene un único token global hasta Fase 5 o se adelantan perfiles/tokens por dispositivo?
- ¿Qué política de privacidad y qué datos se pueden mostrar en la pantalla de conexión (nombre del servidor, versión, última sincronización)?

### Fase 2 — Streaming y biblioteca

- **Token en audio:** ¿`AVPlayer`/`AVURLAsset` en iOS 16 envía correctamente `Authorization: Bearer`, o hace falta aceptar `?token=` o una URL firmada de corta duración para audio, portada y letra? Esta decisión está abierta en el contrato y conviene probarla temprano en el iPhone real.
- ¿La biblioteca se muestra como lista plana con búsqueda/filtros o se agrega navegación por artista, álbum y género con facetas?
- ¿Orden por defecto de la biblioteca (agregados recientes, título o artista)? ¿Alcanza la paginación del contrato o se necesita otro tamaño de página?
- ¿Qué hacer cuando un tema no tiene portada incrustada ni archivo de portada: mostrar solo un placeholder o aceptar el fallback a la miniatura remota de YouTube?
- ¿Las listas son solo lectura en Fase 2 o ya se permite crear/editar desde el celular antes de tener sincronización offline?
- ¿Se muestra la letra en Fase 2 (el endpoint existe en el contrato) o se deja como extra de Fase 5?
- ¿Cómo se comporta la app con bibliotecas muy grandes (miles de temas): paginación clásica, carga incremental o caché local de metadatos desde Fase 2?

### Fase 3 — Sin conexión y sincronización

- ¿Qué motor de persistencia local se usa (Core Data, SQLite o archivos + metadatos)? Debe ser compatible con iOS 16; SwiftData queda descartado.
- ¿Se descarga el archivo original tal cual o se quiere transcribir/transcodificar a una calidad menor? Si se transcodifica, ¿lo hace el servidor o el dispositivo?
- ¿Límite de almacenamiento en el iPhone y política de limpieza? ¿Descargas solo por WiFi o también con datos móviles?
- ¿Las listas se pueden editar completamente sin conexión desde el primer día o primero se sincroniza solo la biblioteca y las listas quedan de solo lectura offline?
- Ante un conflicto `412`, ¿la app muestra el estado actual y deja elegir, sobrescribe con confirmación o intenta fusionar automáticamente?
- ¿Qué retención y política de resincronización completa se acuerda para el feed de cambios (cursor vencido `410`)?
- ¿Las descargas desactualizadas se reemplazan solas cuando cambia la revisión/ETag del tema o se avisa y se descarga a pedido?

### Fase 4 — Búsqueda y descargas

- ¿La búsqueda de canciones y álbumes la hace siempre la PC a través de `/api/v1/` o la app consulta directamente a servicios externos? La propuesta es que la PC sea la única que hable con `yt-dlp` e iTunes.
- Para descargar un álbum, ¿el servidor resuelve cada tema con su matcher o la app busca tema por tema y el usuario elige?
- ¿Alcanza con sondeo periódico de la cola o se quiere SSE/WebSocket? ¿Se conservan los trabajos terminados al reiniciar?
- ¿Se permite reintentar trabajos fallidos/cancelados y quitarlos de la cola desde el celular?
- ¿País de iTunes fijo en la PC o configurable por búsqueda? ¿Cuántos resultados y qué límites de uso se muestran?

### Fase 5 — Extras y perfiles

- ¿Letras solo en texto con desplazamiento o sincronizadas con tiempos? ¿Qué hacer con archivos `.lrc` sin tiempos?
- ¿Opciones del temporizador de sueño (15/30/45/60 minutos, fin de tema) y si debe hacer fundido antes de detener?
- ¿La normalización de volumen se calcula en la PC y viaja como ganancia por tema, o se calcula en el dispositivo? ¿Qué objetivo de loudness y qué rango de ajuste se usa?
- ¿La biblioteca es compartida entre perfiles o cada perfil ve solo parte? ¿Las listas son privadas por defecto o compartidas con dueño? ¿Quién administra?
- ¿Cómo se asocia el primer token a una persona (generado en la PC, QR, ingreso manual)? ¿Qué pasa con las listas existentes al migrar a perfiles?
- ¿Se mantiene soporte para iPad (`TARGETED_DEVICE_FAMILY` actual incluye iPhone e iPad) o se prioriza solo iPhone?

### Distribución y mantenimiento

- ¿Se sigue con AltStore Classic y cuenta Apple gratuita (renovación semanal) o se evalúa una cuenta de desarrollador paga/TestFlight para reducir la fricción?
- ¿Hasta cuándo se mantiene iOS 16 como mínimo? ¿Hay fecha para dejar de soportar el iPhone 8?
- ¿La documentación de instalación se mantiene solo en este repo o se agrega una guía corta para otras personas?

---

## Ideas futuras

### Android como segunda app con la misma API

- Crear una app Android (por ejemplo Kotlin + Jetpack Compose) que consuma exactamente el mismo contrato `/api/v1` del repo privado `Music-App`, sin agregar endpoints específicos de iOS.
- Reutilizar la misma lógica de conexión, paginación, sincronización incremental, cola de descargas y perfiles; el servidor sigue siendo la fuente de verdad.
- En Android usar `Media3`/ExoPlayer para reproducción y audio en segundo plano, `WorkManager` o descargas gestionadas para el modo sin conexión, y `EncryptedSharedPreferences`/Keystore para el token.
- Validar el contrato con pruebas de integración compartidas o una colección de ejemplos para que ambas apps no se desalineen.
- Diseñar desde ahora las respuestas JSON sin suposiciones exclusivas de Swift/iOS (fechas ISO 8601, IDs opacos, paginación y errores estables).

### Distribución a familiares

- Usar los perfiles y tokens por persona de la Fase 5 para que cada persona tenga su propio acceso, listas y descargas sin compartir un token global.
- Preparar una guía simple de instalación (AltStore/AltServer o TestFlight si se decide cuenta paga) y un alta de perfil guiada desde la PC, idealmente con QR para evitar escribir direcciones o tokens a mano.
- Definir si la instalación y renovación queda a cargo de cada persona o si se centraliza en una PC que actúe como AltServer; documentar la renovación semanal y el límite de apps de la cuenta gratuita.
- Evaluar HTTPS o Tailscale compartido para acceso remoto seguro, con reglas claras de privacidad y separación de bibliotecas/listas.
- Pensar en un modo “familia” con listas compartidas y roles (administrador/miembro) una vez estabilizada la Fase 5.

### Otras mejoras posibles

- CarPlay y Android Auto, widgets en la pantalla de inicio/pantalla bloqueada y atajos de Siri/App Intents (compatibles con iOS 16 cuando corresponda).
- Reproducción sin pausas (gapless), crossfade y ecualizador.
- Búsqueda por voz y filtros guardados; listas inteligentes por género, año o favoritos.
- Exportar/importar copias de seguridad de ajustes y listas; diagnóstico de conexión integrado en la app.
- Cliente web mínimo para la PC o la red local que use el mismo contrato `/api/v1`.
