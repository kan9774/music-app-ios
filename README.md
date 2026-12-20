# Music App (iOS)

Reproductor mínimo para una URL de audio de la biblioteca de **Music App**, pensado para un **iPhone 8 con iOS 16.7.16**.

La app tiene una sola pantalla:

- campo para pegar una URL de audio (`http` o `https`);
- botón **Reproducir / Pausar**;
- estado visible (listo, cargando, reproduciendo, en pausa o error con su mensaje);
- audio en segundo plano y controles de play/pause en la pantalla de bloqueo.

No hay ninguna URL fijada en el código: la URL se ingresa en la app.

## Cómo se compila

El proyecto se describe en `project.yml` y se genera con **XcodeGen** dentro de GitHub Actions. El `.xcodeproj` generado no se versiona.

El workflow [`Build unsigned IPA`](.github/workflows/build-ipa.yml) corre con:

- runner `macos-15`;
- Xcode **16.4** fijado explícitamente;
- XcodeGen **2.49.1**;
- `actions/checkout@v7.0.1` y `actions/upload-artifact@v7.0.2`.

Se dispara automáticamente en cada push a `main` y también a mano con **Run workflow**.

## Cómo bajar el `.ipa`

1. Entrá al repo en GitHub → pestaña **Actions**.
2. Abrí la ejecución del workflow **Build unsigned IPA** (la más reciente que termine en verde).
3. Abajo de la página, en **Artifacts**, descargá `MusicApp-unsigned` (zip).
4. Descomprimí el zip: adentro está `MusicApp.ipa`.

El artefacto se retiene **14 días**. El `.ipa` se genera **sin firma**: es normal que SideStore lo modifique al firmarlo con tu cuenta Apple gratuita.

## Cómo pasarlo al iPhone e instalarlo con SideStore

1. Subí `MusicApp.ipa` a **iCloud Drive** (también sirve OneDrive, Google Drive, correo o AirDrop).
2. En el iPhone, abrí **Archivos** y ubicá el `.ipa`.
3. Abrí **LocalDevVPN** y tocá **Connect** (debe estar conectada para instalar/renovar apps).
4. Abrí **SideStore** → **My Apps** → botón **“+”** → elegí el `.ipa` desde **Archivos**.
5. SideStore lo firma con tu Apple Account y lo instala. Si lo pide, tocá **Yes / Refresh Now**.

Recordatorios con cuenta gratuita:

- el dispositivo debe tener passcode y el **modo desarrollador** activado;
- hay que confiar el perfil de desarrollador en Ajustes;
- las apps duran **7 días**: abrí SideStore con LocalDevVPN conectada para refrescarlas antes de que venzan;
- SideStore cuenta dentro del límite de 3 apps activas por dispositivo.

## Red (temporal)

Las URLs apuntarán al PC por **Tailscale** (`100.x` o nombre MagicDNS), por eso el `Info.plist` habilita `NSAllowsArbitraryLoads` para permitir `http` por ahora. Está marcado con un `TODO` para restringirlo más adelante.

**No pongas IPs, nombres MagicDNS, tokens, rutas personales ni credenciales en el repo.**

## Estado

Ver [`docs/ESTADO.md`](docs/ESTADO.md).
