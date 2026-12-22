package com.edde746.plezy.shared

/**
 * What the system's caption settings say, as Android reports them (`CaptioningManager`), free of Android
 * classes so the rule below runs in JVM tests. A colour or edge the user's style leaves unset is null.
 */
internal data class RawCaptionStyle(
  val enabled: Boolean,
  val fontScale: Float,
  val textColor: Int?,
  val backgroundColor: Int?,
  val edgeType: Int?,
  val edgeColor: Int?,
)

/**
 * Which of the system's caption settings the app should follow.
 *
 * A phone nobody ever touched the caption settings on still reports Android's stock style from
 * `CaptioningManager`: font scale 1.0 and the default preset (white text, black background, no edge, black edge
 * colour), every part "set". Following that would turn every subtitle into a black box, so a part counts only when
 * the user really chose it:
 *  - captions switched on: the style as reported, every part set (the look Android's own players draw);
 *  - captions off: only the parts that differ from the stock style, and a font scale other than 1.0.
 * When nothing is left the result is null: no system style, the app looks as it always did.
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
    val follow = raw.enabled
    val style = HashMap<String, Any>()
    val scale = raw.fontScale
    if (scale.isFinite() && scale > 0f && (follow || scale != 1f)) style["textScale"] = scale.toDouble()
    raw.textColor?.takeIf { follow || it != STOCK_TEXT }?.let { style["textColor"] = it }
    raw.backgroundColor?.takeIf { follow || it != STOCK_BACKGROUND }?.let { style["backgroundColor"] = it }
    raw.edgeType?.takeIf { follow || it != EDGE_NONE }?.let { edge(it) }?.let { style["edge"] = it }
    raw.edgeColor?.takeIf { follow || it != STOCK_EDGE_COLOR }?.let { style["edgeColor"] = it }
    return style.takeIf { it.isNotEmpty() }
  }

  /** Raised, depressed and drop shadow edges draw alike; the app has one "shadow". */
  private fun edge(type: Int): String? = when (type) {
    EDGE_NONE -> "none"
    EDGE_OUTLINE -> "outline"
    EDGE_DROP_SHADOW, EDGE_RAISED, EDGE_DEPRESSED -> "shadow"
    else -> null
  }
}
