# Instalación y renovación en el iPhone

Guía para bajar el `.ipa` generado por GitHub Actions, instalarlo con **AltStore Classic** y renovarlo cada semana usando **AltServer** en la PC. Está pensada para el iPhone 8 con iOS 16.7.16, pero aplica a cualquier iPhone compatible con iOS 16 o superior.

> **Importante:** este repositorio es público. No escribas acá tokens, direcciones IP, nombres de personas ni rutas personales.

## Qué se necesita

- Una PC con **AltServer** instalado y funcionando (AltStore Classic para Windows requiere las versiones de escritorio de iTunes y iCloud de Apple, según indique el propio AltStore).
- **AltStore** ya instalado en el iPhone.
- La PC y el iPhone conectados a la **misma red WiFi** para instalar y renovar.
- Una cuenta Apple (puede ser gratuita) iniciada en AltStore.
- En el iPhone: **código de acceso (passcode)** activo y **modo desarrollador** habilitado (Ajustes → Privacidad y seguridad → Modo desarrollador; requiere reiniciar).
- Para escuchar música desde el servidor: **Tailscale** instalado y conectado en la PC y en el iPhone, y la app de escritorio de Music-App encendida con el servidor activo.

## 1. Bajar el artefacto desde GitHub Actions

1. Entrá al repositorio en GitHub y abrí la pestaña **Actions**.
2. Elegí el workflow **Build unsigned IPA** y abrí el último run que haya terminado en **verde**.
3. En la parte inferior de la página, en **Artifacts**, descargá `MusicApp-unsigned` (es un archivo `.zip`).
4. Descomprimí el zip en la PC: adentro está `MusicApp.ipa`.

Notas:

- El artefacto se conserva **14 días**. Si ya expiró, abrí el workflow y usá **Run workflow** para generar uno nuevo (o esperá al próximo push a `main`).
- El `.ipa` se genera **sin firma**. Es normal: AltStore lo firma con tu cuenta Apple al instalarlo.
- No subas el `.ipa` ni capturas con datos personales al repositorio.

## 2. Pasar el `.ipa` al iPhone

Elegí cualquiera de estas formas:

- Subir `MusicApp.ipa` a **iCloud Drive**, OneDrive o Google Drive y abrirlo desde la app **Archivos** del iPhone.
- Enviarlo por correo a vos mismo y guardarlo en **Archivos**.
- Enviarlo por **AirDrop** desde un dispositivo Apple.
- Conectarlo por cable y copiarlo a la app **Archivos** del iPhone.

Lo importante es que `MusicApp.ipa` quede guardado y localizable en la app **Archivos** del iPhone.

## 3. Instalar con AltStore Classic

1. Encendé la PC, iniciá sesión en Windows y asegurate de que **AltServer esté ejecutándose** (icono en la bandeja del sistema).
2. Conectá el iPhone a la **misma red WiFi** que la PC.
3. Abrí **AltStore** en el iPhone y entrá a **My Apps**.
4. Tocá el botón **“+”** y elegí `MusicApp.ipa` desde **Archivos**.
5. AltStore te pedirá la cuenta Apple si es la primera vez y firmará la app. Esperá a que termine la instalación.
6. Si aparece un aviso para confiar en el desarrollador, andá a **Ajustes → General → VPN y gestión de dispositivos** y confiá en el perfil correspondiente.
7. Si iOS pide activar el **modo desarrollador**, activalo y reiniciá el iPhone.
8. Abrí **Music App** y probá pegar una URL de audio del servidor para confirmar que reproduce.

Si ya tenías una versión anterior instalada, AltStore actualiza la app manteniendo el mismo identificador; no hace falta borrarla primero.

## 4. Renovación semanal con AltServer

Con una cuenta Apple gratuita, las apps instaladas con AltStore vencen a los **7 días**. Hay que renovarlas antes de que venzan o la app dejará de abrir.

1. Dejá la **PC encendida** con **AltServer corriendo** y el iPhone en la **misma WiFi**.
2. Abrí **AltStore** en el iPhone → **My Apps**.
3. Tocá **Refresh** en Music App (o **Refresh All** para renovar también AltStore y las demás apps).
4. Esperá a que AltServer firme de nuevo la app. Si todo salió bien, la fecha de vencimiento se corre una semana.
5. Verificá que AltStore tenga permitida la actualización en segundo plano en Ajustes del iPhone para que intente renovar solo cuando esté en la misma WiFi con AltServer disponible. Aun así, conviene abrir AltStore y renovar manualmente antes del día 7.

Recordatorios de cuenta gratuita:

- **Límite de 3 apps activas** por cuenta/dispositivo; AltStore también cuenta dentro del límite.
- Si una app vence, normalmente se puede renovar desde AltStore; si no, reinstalá el `.ipa` con el mismo procedimiento del punto 3.
- Si AltServer no encuentra el iPhone, revisá que estén en la misma WiFi, que AltServer esté abierto, que el firewall de Windows permita la conexión y que iTunes/iCloud funcionen. Para renovar, probá también con **Tailscale apagado** (ver abajo) o con el iPhone conectado por cable USB.

## 5. Tailscale, servidor y la VPN que se cuelga

La app necesita **Tailscale** para llegar al servidor de Music-App en la PC cuando no está en la misma red local, y el servidor de Music-App tiene que estar encendido. Tailscale **no** es necesario para que AltStore instale o renueve la app: para eso importa la WiFi local con AltServer.

Si la app no conecta, no carga la biblioteca o no reproduce:

1. En el iPhone, abrí **Tailscale** y tocá **Disconnect** (o apagá la VPN desde Ajustes).
2. Esperá unos segundos y volvé a tocar **Connect**.
3. En la PC, verificá que Tailscale también esté conectado y que Music-App esté abierta con el servidor activo.
4. Si estabas instalando o renovando con AltStore, apagá Tailscale durante la renovación y volvé a prenderla después para usar la app.

Otras comprobaciones útiles:

- Confirmá que el iPhone y la PC usan la misma cuenta de Tailscale.
- Si cambiaste de red WiFi, apagá y prendé Tailscale en ambos dispositivos.
- Si el servidor no responde, cerrá y volvé a abrir Music-App en la PC y verificá que el servidor esté habilitado.
- No pegues tokens ni direcciones IP en issues, capturas ni archivos del repo.

## Problemas frecuentes

| Síntoma | Qué revisar |
|---|---|
| No aparece el artefacto en Actions | Que el último run esté en verde y que no hayan pasado más de 14 días; si expiró, ejecutá **Run workflow**. |
| AltStore no instala el `.ipa` | Que el archivo esté completo en **Archivos**, que haya passcode y modo desarrollador, y que AltServer esté corriendo en la misma WiFi. |
| “No se puede verificar la app” o similar | Confiá el perfil de desarrollador en Ajustes → General → VPN y gestión de dispositivos. |
| La app se cierra al abrir | El certificado puede haber vencido; renovala desde AltStore con AltServer. |
| AltStore no ve a AltServer | Misma WiFi, PC encendida, AltServer abierto, firewall/iTunes/iCloud, y Tailscale apagado durante la renovación. |
| No reproduce la URL | Servidor de Music-App encendido, Tailscale conectado en iPhone y PC, URL/token correctos (sin compartirlos). |
