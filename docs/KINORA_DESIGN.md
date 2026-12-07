# Kinora — guía de diseño para el código

Las maquetas están en `docs/design/*.dc.html` (HTML; las imágenes `/_blob/...`
no cargan, son de ejemplo). Léelas para medidas, textos y orden de secciones.

| Maqueta | Pantalla en código |
|---|---|
| Arranque | animación de arranque (logo que crece y revela la app) |
| Bienvenida, Conectar, Servidor | primera vez / agregar servidor (Plex o Jellyfin) |
| Perfiles | `screens/profile/profile_switch_screen.dart` |
| Main | Inicio (`screens/discover_screen.dart`) |
| Pelicula, Serie | `screens/media_detail_screen.dart` |
| TV | `screens/livetv/` |
| Buscar | `screens/search_screen.dart` |
| Ajustes | `screens/settings/settings_screen.dart` |
| Reproductor | `widgets/video_controls/` |
| Movimiento | reglas de animación (abajo) |

## Sistema
Todo sale de `lib/kinora/kinora.dart` — no inventes colores, radios ni curvas nuevas.

- Fondo negro puro. Texto blanco; secundario blanco 70 %, terciario 55 %.
- **Sin color de acento: todo es blanco sobre negro.** La única excepción es la etiqueta
  roja "EN VIVO" (`KColors.live`). Barras de progreso, interruptores encendidos y botón
  principal: blancos (texto negro). No hay naranja en ninguna parte (`KColors.accent`
  quedó en blanco solo por compatibilidad; no lo uses).
- Fuente Inter (incluida). Títulos bold con tracking negativo, como iOS.
- Liquid Glass: `GlassSurface`, `GlassCircle`, `GlassCapsule`. Barra de pestañas: `GlassSurface.nav`.
- Barra de pestañas del teléfono (`lib/kinora/shell/`): **Inicio, Películas, Series, TV** y el
  círculo de Buscar aparte. Pestaña activa: icono y texto blanco puro (`KColors.tabActive`) sobre la
  píldora de vidrio más clara; inactivas: blanco al 55 % (`KColors.tabIdle`). Películas/Series abren
  la biblioteca de ese tipo con la pantalla de bibliotecas de Plezy (si hay varias, se cambian con el
  menú de vidrio del título o manteniendo pulsada la pestaña; sin bibliotecas de ese tipo la pestaña
  no aparece). TV solo si algún servidor tiene TV en vivo. Bibliotecas, Explorar y Descargas están en
  el menú del avatar de Inicio; sin conexión la barra muestra Descargas (y Ajustes) como Plezy.
- Sobre fotos: `ProgressiveBlur` detrás de títulos — hoy es solo un degradado suavizado hacia el tinte
  (sin desenfoque: no lee el fondo, así que cuesta lo mismo al desplazar o en la transición a la ficha).
- Contenido que pasa por debajo del encabezado y de la barra: `ScrollEdgeFade`.
- Logos: `assets/kinora/logo.svg` (K blanca), `assets/kinora/brands/*.svg` (Dolby, Netflix, HBO,
  Apple TV, Paramount+, Crunchyroll, DTS, Plex, Jellyfin, MUBI) — todos blancos y monocromos.
- Insignias de calidad (4K, HDR, Dolby Vision, Atmos, CC, AD): todas de 13 px de alto, en una línea.

## Movimiento (obligatorio)
- Resortes de `KMotion` (`smooth`, `snappy`, `bouncy`), no tiempos fijos lineales.
- Todo interrumpible: si el usuario toca a mitad, se sigue desde el valor y velocidad actuales.
- Rebote iOS en todas las listas (ya global con `KinoraScrollBehavior`). No pongas
  `ClampingScrollPhysics` ni `physics:` propias salvo motivo real.
- Recargar jalando hacia abajo: `KinoraRefreshSliver` como primer sliver.
- Tarjeta → ficha: envuelve el arte de cada tarjeta en `KHeroSource(id:, image:, borderRadius:)`.
  La ruta de la ficha crece desde esa tarjeta y al deslizar a la derecha o hacia abajo se encoge de vuelta.
- Botones/tarjetas tocables: `Pressable` (se hunden 4 % y regresan con resorte).
- Hojas ("MÁS", audio, subtítulos): suben con resorte, se cierran arrastrando hacia abajo.
- Imágenes: aparecen con fundido corto, nunca de golpe.
- `KMotion.reduced(context)` → solo fundidos; el vidrio cae a un tinte sin desenfoque.

## Fluidez (prioridad)
- 60/120 fps en un Android de gama media (y en paneles 1440p a 120 Hz).
- **Nada de `BackdropFilter` en lo que se desplaza ni a todo lo ancho sobre contenido que se desplaza**
  (encabezados, franjas, héroes). Cada lectura del fondo se repite en cada cuadro del scroll.
- Vidrio real solo en piezas flotantes pequeñas: barra de pestañas y búsqueda, campo de búsqueda,
  círculos atrás/compartir de la ficha, hojas, controles del reproductor. Se comparte un `BackdropGroup` global.
- Todo `CustomScrollView`/lista con controles de vidrio va dentro de `FlatGlassScope`: ahí `GlassSurface`
  pinta un tinte más denso y el borde, sin leer el fondo.
- Transición tarjeta → ficha: nunca `Opacity` sobre la página entera; solo transform/clip y el arte de la
  tarjeta (una imagen) se desvanece encima. La ficha difiere filas y el fondo en alta hasta que la ruta aterriza.
- `RepaintBoundary` alrededor de carruseles y de lo que se anima seguido.
- Imágenes con tamaño de caché acorde (`cacheWidth`/`memCacheWidth`), como ya hace Plezy.
- No reconstruyas pantallas completas en cada tick de animación: `AnimatedBuilder` con `child`.

## Alcance
Esto es la versión de **teléfono**. No rompas el modo TV/escritorio de Plezy: si una pantalla
tiene ramas para TV (`PlatformDetector.isTV()`, `isDesktop(context)`), deja la rama de TV como está y aplica
el diseño nuevo a la rama táctil/móvil.
