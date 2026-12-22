package com.edde746.plezy.shared

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SystemCaptionStyleMapperTest {
  private val white = 0xFFFFFFFF.toInt()
  private val black = 0xFF000000.toInt()
  private val yellow = 0xFFFFFF00.toInt()

  // What CaptioningManager returns on a device nobody touched: scale 1.0, the stock preset, every part "set".
  private val stock = RawCaptionStyle(
    fontScale = 1f, textColor = white, backgroundColor = black, edgeType = 0, edgeColor = black,
  )

  @Test
  fun `a device nobody touched follows nothing`() {
    assertNull(SystemCaptionStyleMapper.toChannel(stock))
  }

  @Test
  fun `a style with every part unset follows nothing`() {
    val unset = RawCaptionStyle(1f, null, null, null, null)
    assertNull(SystemCaptionStyleMapper.toChannel(unset))
  }

  @Test
  fun `a chosen style is followed whole, its black background included`() {
    val style = SystemCaptionStyleMapper.toChannel(stock.copy(textColor = yellow))!!
    assertEquals(
      mapOf<String, Any>("textColor" to yellow, "backgroundColor" to black, "edge" to "none", "edgeColor" to black),
      style,
    )
  }

  @Test
  fun `a font scale other than one is followed on its own`() {
    val style = SystemCaptionStyleMapper.toChannel(stock.copy(fontScale = 1.5f))!!
    assertEquals(mapOf<String, Any>("textScale" to 1.5), style)
  }

  @Test
  fun `a part the style leaves unset is left out`() {
    val style = SystemCaptionStyleMapper.toChannel(
      RawCaptionStyle(2f, textColor = yellow, backgroundColor = null, edgeType = null, edgeColor = null),
    )!!
    assertEquals(setOf("textScale", "textColor"), style.keys)
  }

  @Test
  fun `raised depressed and drop shadow edges are one shadow, unknown edges are left out`() {
    for (type in listOf(2, 3, 4)) {
      assertEquals("shadow", SystemCaptionStyleMapper.toChannel(stock.copy(edgeType = type))!!["edge"])
    }
    assertNull(SystemCaptionStyleMapper.toChannel(stock.copy(edgeType = 9))!!["edge"])
  }

  @Test
  fun `a nonsense font scale is ignored`() {
    for (scale in listOf(0f, -1f, Float.NaN, Float.POSITIVE_INFINITY)) {
      assertNull(SystemCaptionStyleMapper.toChannel(stock.copy(fontScale = scale)))
    }
  }
}
