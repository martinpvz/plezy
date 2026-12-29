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
  El marco va redondeado todo el vuelo (solo se cuadra al tocar los bordes de la pantalla) y aterriza con el
  radio exacto de la tarjeta, en el mismo cuadro en que la tarjeta real vuelve a pintarse.
  `id` es el `globalKey` del elemento. La ruta solo usa la tarjeta tocada si es de su elemento (`heroIds`): una
  ficha abierta desde un menú o un botón entra deslizando. Si el elemento está en dos filas, solo se oculta y se
  usa la tarjeta que se tocó. No envuelvas en `KHeroSource` lo que abre el reproductor.
- Una tarjeta oculta por su ficha nunca queda en negro: se muestra sola si la desmontan o si su hueco pasa a otro
  elemento. Si al volver la tarjeta ya no está, es de otro elemento o saltó de sitio, la ficha deja el vuelo y sale
  con el fundido (nunca vuela a un lugar equivocado).
- Inicio no cambia lo que muestra mientras una ficha lo cubre ni mientras esa ficha sale (`KRouteCover`): lo que
  llegó entretanto (Seguir viendo reordenado) se aplica cuando la salida terminó del todo. Las filas llevan una
  llave por elemento (`globalKey`), así que al reordenarse cada tarjeta se mueve con su elemento y se desliza a su
  nuevo sitio (`HubSection`); el héroe sigue en el elemento que mostraba.
- Lo que una tarjeta calienta o precarga (`KDetailHeroImage.warm` / `KDetailHeroPrefetch`) es el arte de la ficha
  que abre: `mediaDetailHeroItemFor(item)` (un episodio abre su serie).
- Entrar a una ficha: el héroe muestra su fondo desde el primer cuadro si ya estaba decodificado (la tarjeta lo
  pide al tocarla; el toque espera como mucho 120 ms, y solo si el archivo ya está en el dispositivo). Si no,
  muestra el arte de la tarjeta desenfocado (`KDetailHeroPlaceholder`, que escucha `KDetailRoute.heroArt`) y el
  fondo se funde encima una sola vez. Nunca negro, nunca un cambio de una imagen a otra.
- Tráiler en el héroe de la ficha (`KDetailHeroTrailer`, solo teléfono, película o serie): nada del tráiler existe
  hasta que la ruta terminó, el contenido está en pantalla y pasó ~1 s sin desplazar. El reproductor
  (`video_player`: textura de Flutter, no la superficie nativa del reproductor) se prepara oculto y en silencio; solo
  tras su primer cuadro se funde una vez sobre el fondo, que sigue debajo. Al terminar se funde de vuelta al fondo
  (sin bucle). Se pausa si el héroe sale de pantalla o hay una hoja abierta; se libera si otra ruta cubre la ficha o
  la app pasa a segundo plano. Al empezar el arrastre o el cierre el vídeo se quita en ese mismo cuadro: los vuelos y
  las texturas congeladas nunca llevan vídeo vivo. Botón de sonido (`KDetailTrailerMuteButton`) a la izquierda de
  Compartir, solo mientras el tráiler se ve; apagado por defecto, la elección dura la sesión. Ajuste: Reproducción ›
  «Reproducir tráilers automáticamente» (Siempre / Solo con Wi-Fi / Nunca). Con movimiento reducido no se reproduce.
- Cambiar de temporada: la fila de episodios mide siempre lo mismo (`KRowSwapSlot`). Las tarjetas anteriores
  quedan atenuadas hasta que llegan las nuevas, que empiezan en el primer episodio. Nada salta en vertical.
- Botones/tarjetas tocables: `Pressable` (se hunden 4 % y regresan con resorte). Las tarjetas de las filas
  (`KPressScale`) esperan 90 ms antes de hundirse, para que un desplazamiento no arranque la animación.
- Hojas ("MÁS", audio, subtítulos): suben con resorte, se cierran arrastrando hacia abajo. Se desplazan con
  `KSheetSlide` (su propia altura, sin reconstruir por cuadro). Las listas dentro de una hoja no rebotan arriba
  (`KSheetScrollPhysics`): jalar hacia abajo desde el tope mueve la hoja; es la única excepción al rebote.
- Imágenes: aparecen con fundido corto, nunca de golpe.
- `KMotion.reduced(context)` → solo fundidos; el vidrio cae a un tinte sin desenfoque.

## Fluidez (prioridad)
- 60/120 fps en un Android de gama media (y en paneles 1440p a 120 Hz).
- **Nada de `BackdropFilter` en lo que se desplaza ni a todo lo ancho sobre contenido que se desplaza**
  (encabezados, franjas, héroes). Cada lectura del fondo se repite en cada cuadro del scroll.
- Vidrio real solo en piezas flotantes pequeñas: barra de pestañas y búsqueda, campo de búsqueda,
  círculos atrás/compartir de la ficha, hojas, controles del reproductor. Se comparte un `BackdropGroup` global.
  El vidrio que coincide en pantalla usa **el mismo filtro** (`GlassSurface.navBlur` / `navSaturation`: barra,
  círculo de Buscar, anillo del avatar): con filtros iguales Impeller desenfoca una vez para todo el grupo.
- Todo `CustomScrollView`/lista con controles de vidrio va dentro de `FlatGlassScope`: ahí `GlassSurface`
  pinta un tinte más denso y el borde, sin leer el fondo.
- Transición tarjeta → ficha: nunca `Opacity` sobre la página entera; solo transform/clip y el arte de la
  tarjeta (una imagen) se desvanece encima. La ficha difiere el contenido del héroe y las filas hasta que la
  ruta aterriza, y entonces los construye en cuadros distintos (`KStagedSliverList`).
- **Lo que se mueve con escala va como textura** (`SnapshotWidget`): la página de abajo durante todo el vuelo y
  la ficha al arrastrarla o salir. Escalar contenido vivo vuelve a rasterizar cada letra en cada escala nueva
  (y llena el atlas de glifos) y repite el desenfoque de la barra en cada cuadro.
- **Texto nunca bajo una escala animada.** Impeller guarda cada glifo por escala (pasos de 1/200): una escala
  animada sobre texto vivo rasteriza todo de nuevo en casi cada cuadro y llena el atlas hasta que hay que
  reconstruirlo (paradas de 40-160 ms). Si el contenido no se puede congelar como textura, escálalo como mapa de
  bits con `KBitmapScale` (filtro de matriz: se rasteriza a tamaño real y se escala la imagen; sin capa en reposo).
  Así van la ficha al entrar, la app bajo la K del arranque, `Pressable` / `KPressScale` y los menús. Excepción:
  lo que lleva vidrio real (lee su fondo) conserva la transformación normal; `Pressable` lo detecta solo.
- Arranque: la K cubre la primera pantalla (opaca, quieta) hasta que su ruta terminó, Inicio tiene sus filas
  (`KinoraLaunchReveal.holdForContent`, con tope) y tres cuadros seguidos llegaron a tiempo; solo entonces se
  anima. Bajo la K quieta se abren las fuentes (`KFontWarmup`). Nada pesado en los cuadros de la animación.
- Reproductor en Android: el vídeo es una superficie nativa bajo Flutter transparente, así que el vidrio del
  reproductor no lee el fondo (`GlassSurface(backdrop: false)` vía `kPlayerGlassReadsVideo`): mismo tinte, sin
  pasadas de desenfoque sobre nada.
- `RepaintBoundary` alrededor de carruseles y de lo que se anima seguido (los puntos del héroe, el arte con
  paralaje, cada fila de Inicio). Atenuar algo pequeño que se anima: por el alfa de sus colores, no con `Opacity`.
- Imágenes con tamaño de caché acorde (`cacheWidth`/`memCacheWidth`), como ya hace Plezy.
- No reconstruyas pantallas completas en cada tick de animación: `AnimatedBuilder` con `child`.

## TV
Se lee desde el sofá y se maneja con cruceta. Todo se dibuja en un lienzo de 1920×1080 (`KTvCanvas`), con las
medidas y tiempos de `lib/kinora/tv/tv_tokens.dart`; no pongas números sueltos.
- **El blanco es dónde estás.** Un solo elemento blanco macizo por pantalla: el que tiene el foco. Todo lo demás,
  Reproducir incluido, es vidrio gris; lo elegido (chip, pestaña) es blanco al 24 %. Las tarjetas llevan aro blanco.
- **Un solo botón:** `KTvButton`. Dos alturas (68 y 56), un tamaño de letra para cada una, siempre cápsula, y aire
  entre ellos (`buttonGap` 24, `chipGap` 16). El peligro es texto rojo, no fondo rojo. No dibujes píldoras a mano.
- **Orilla y tamaños:** todo empieza a 80 del borde izquierdo. Título de página 64. Ningún texto bajo 23 (los
  sellos 4K, CC o PG-13 son marcas, no texto).
- **Movimiento:** arranca rápido y se asienta suave (`KTv.settle`): foco 340 ms, desplazamiento 420 ms. OK hunde la
  tarjeta (`KTvFocusable` lo hace solo). El título de la fila activa va encendido y los demás al 45 %. Un texto que
  cambia sale primero y luego entra el nuevo (`KTvTextSwap`), nunca los dos encima.
- **Tarjetas:** las anchas llevan el logo del título (o su nombre si no hay), el avance debajo y una sola línea abajo.
  Como mucho una etiqueta, y nunca junto a avance, palomita o contador.
- **Reproductor:** todo lo que se puede elegir está debajo de la barra y se recorre con izquierda y derecha; arriba solo
  queda leer (logo del título, episodio y sellos, hora y a qué hora termina). Orden de la fila: Episodios o Escenas,
  Siguiente, −10, pausa, +10 y la cápsula de iconos; debajo, los audios rápidos. No pongas nada seleccionable entre la
  barra y el título. Al adelantar, la burbuja de la barra lleva la foto de ese momento y tapa al título, no lo empuja.
  En pausa, a los 6 s sin tocar el control, sale `KTvPauseCard`; cualquier tecla la quita y Atrás solo la quita a ella.
  Aquí el vidrio es `KTvGlassDecoration` (tinte y canto, sin leer el video) y la barra avanza una vez por segundo.
- **Coste:** en Fire TV pinta Skia y cualquier cambio redibuja la ventana entera. Anima solo escala y opacidad de
  piezas chicas; degradados a pantalla completa, horneados (`RasterizedGradient`); nada de desenfoque en vivo.

## Alcance
Cada aparato tiene su propia versión: teléfono y tableta, escritorio (`lib/kinora/desktop/`) y TV
(`lib/kinora/tv/`). Un cambio en una no debe mover un píxel de las otras. Las puertas están en
`lib/kinora/phone_layout.dart` y `lib/kinora/tv/tv_layout.dart`; si una pantalla de Plezy tiene ramas por aparato, toca
solo la que corresponde.
