package com.edde746.plezy.shared

/**
 * What the system's caption settings say, as Android reports them (`CaptioningManager`), free of Android
 * classes so the rule below runs in JVM tests. A colour or edge the user's style leaves unset is null.
 */
internal data class RawCaptionStyle(
  val fontScale: Float,
  val textColor: Int?,
  val backgroundColor: Int?,
  val edgeType: Int?,
  val edgeColor: Int?,
)

/**
 * Which of the system's caption settings the app should follow.
 *
 * A device nobody ever set a caption style on still reports Android's stock one from `CaptioningManager`: font
 * scale 1.0 and the default preset (white text, black background, no edge, black edge colour), every part "set".
 * Following that would put every subtitle in a black box, also for people who only switched captions on. So:
 *  - the look counts when it is not the stock one, and then whole: yellow on black keeps its black background;
 *  - the font scale counts when it is not 1.0, on its own.
 * Whether captions are switched on does not matter. When nothing is left the result is null: no system style, the
 * app looks as it always did.
 */
internal object SystemCaptionStyleMapper {
  // CaptioningManager.CaptionStyle.EDGE_TYPE_*
  private const val EDGE_NONE = 0
  private const val EDGE_OUTLINE = 1
  private const val EDGE_DROP_SHADOW = 2
  private const val EDGE_RAISED = 3
  private const val EDGE_DEPRESSED = 4

  // The stock style: CaptionStyle.DEFAULT_CUSTOM (white on black, no edge, black edge colour).
  private const val STOCK_TEXT = 0xFFFFFFFF.toInt()
  private const val STOCK_BACKGROUND = 0xFF000000.toInt()
  private const val STOCK_EDGE_COLOR = 0xFF000000.toInt()

  /** The `com.plezy/caption_style` reply for [raw]: only the parts to follow, ARGB ints, or null for none. */
  fun toChannel(raw: RawCaptionStyle): Map<String, Any>? {
    val style = HashMap<String, Any>()
    val scale = raw.fontScale
    if (scale.isFinite() && scale > 0f && scale != 1f) style["textScale"] = scale.toDouble()
    if (!isStock(raw)) {
      raw.textColor?.let { style["textColor"] = it }
      raw.backgroundColor?.let { style["backgroundColor"] = it }
      raw.edgeType?.let(::edge)?.let { style["edge"] = it }
      raw.edgeColor?.let { style["edgeColor"] = it }
    }
    return style.takeIf { it.isNotEmpty() }
  }

  private fun isStock(raw: RawCaptionStyle): Boolean =
    (raw.textColor ?: STOCK_TEXT) == STOCK_TEXT &&
      (raw.backgroundColor ?: STOCK_BACKGROUND) == STOCK_BACKGROUND &&
      (raw.edgeType ?: EDGE_NONE) == EDGE_NONE &&
      (raw.edgeColor ?: STOCK_EDGE_COLOR) == STOCK_EDGE_COLOR

  /** Raised, depressed and drop shadow edges draw alike; the app has one "shadow". */
  private fun edge(type: Int): String? = when (type) {
    EDGE_NONE -> "none"
    EDGE_OUTLINE -> "outline"
    EDGE_DROP_SHADOW, EDGE_RAISED, EDGE_DEPRESSED -> "shadow"
    else -> null
  }
}
