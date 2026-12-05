# Kinora

Kinora es un fork de [Plezy](https://github.com/edde746/plezy) (GPL-3.0). Cambiamos sobre todo lo visual y la
identidad de la app, y seguimos trayendo las actualizaciones de Plezy. Kinora no está hecho ni respaldado por el
proyecto Plezy.

## Remotos

| Remoto     | Repositorio                                    | Uso                                  |
|------------|------------------------------------------------|--------------------------------------|
| `origin`   | `martinpvz/plezy`                              | Nuestro trabajo                      |
| `upstream` | `edde746/plezy`                                | Solo lectura: traer cambios de Plezy |

Al clonar:

```bash
git clone https://github.com/martinpvz/plezy.git kinora
cd kinora
git remote add upstream https://github.com/edde746/plezy.git
git remote set-url --push upstream DISABLED   # evita empujar al original por error
```

## Ramas

- **`main`**: la versión estable de Kinora. Nunca se trabaja directo en ella; todo entra por pull request.
- **Ramas de trabajo**, que salen de `main` y vuelven a ella por pull request:
  - `feat/<tema>`: algo nuevo o un cambio visual (`feat/tema-colores`)
  - `fix/<tema>`: una corrección
  - `chore/<tema>`, `ci/<tema>`, `docs/<tema>`: mantenimiento, automatización, documentación
- **`sync/upstream-AAAA-MM-DD`**: para traer cambios de Plezy (ver abajo).

Los pull requests de trabajo se fusionan con **squash**. Los de sincronización con Plezy se fusionan con **merge commit**,
nunca squash ni rebase: si se aplastan, git pierde la pista de qué commits de Plezy ya tenemos y la siguiente
sincronización repite conflictos.

## Traer cambios de Plezy

```bash
git fetch upstream
git switch -c sync/upstream-$(date +%F) origin/main
git merge upstream/main          # resolver conflictos si los hay
git push -u origin HEAD          # y abrir el pull request hacia main
```

## Reglas para que las sincronizaciones sean fáciles

- Cambiar lo mínimo en archivos de Plezy. Lo nuevo de Kinora va en archivos propios (por ejemplo `lib/kinora/`,
  `.github/workflows/kinora-*.yml`).
- Los nombres internos (`com.edde746.plezy` en Kotlin y el paquete Dart `plezy`) se quedan como están. Lo que ve el
  usuario (nombre, ID de la app `com.kinora.app`, íconos) sí es de Kinora.
- No usar servicios de Plezy (`ice.plezy.app`, `bugs.plezy.app`, sus registros de Trakt, AniList, etc.). Ver
  [`TRADEMARKS.md`](TRADEMARKS.md).

## Compilar (y cuidar los minutos de Actions)

Nada compila solo: los flujos de Kinora se lanzan a mano, una vez por tanda de cambios.

- **Juntar cambios**: varios cambios relacionados van en una misma rama y un solo pull request. Se compila una vez,
  al final, no en cada commit.
- **`Kinora Android`**: pestaña Actions → *Kinora Android* → *Run workflow*, eligiendo la rama a compilar. Los APK
  quedan como artefacto del run (`kinora-arm64-v8a.apk` es el de casi todos los celulares y teles modernos;
  `kinora-armeabi-v7a.apk`, el de Fire TV y equipos de 32 bits).
- **`Kinora native deps mirror`**: también a mano. Copia a la pre-release `native-deps` de este repo los archivos
  nativos que el build descarga de otros repos (libmpv, libdovi, FFmpeg), para compilar en entornos que no llegan a
  ellos. Correrlo una vez, y otra cuando una sincronización con Plezy cambie esas versiones.
- **CI de Plezy** (`CI`, `Build`, `Update packages`): son los flujos del proyecto original y gastan muchos minutos
  (iOS, macOS, Windows…). Se mantienen **desactivados** en este fork desde la pestaña Actions (… → *Disable
  workflow*), sin tocar sus archivos para no generar conflictos al sincronizar. Las pruebas se corren antes, fuera de
  Actions.
- **Firma**: con los secretos `KINORA_KEYSTORE_BASE64`, `KINORA_STORE_PASSWORD`, `KINORA_KEY_PASSWORD` y
  `KINORA_KEY_ALIAS` los APK se firman con la llave de Kinora y se actualizan uno sobre otro. Sin ellos se firman con
  una llave de prueba distinta en cada build, y hay que desinstalar antes de instalar el siguiente.
