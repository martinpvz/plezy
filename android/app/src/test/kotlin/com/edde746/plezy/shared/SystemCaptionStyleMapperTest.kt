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
    enabled = false, fontScale = 1f, textColor = white, backgroundColor = black, edgeType = 0, edgeColor = black,
  )

  @Test
  fun `a device nobody touched follows nothing`() {
    assertNull(SystemCaptionStyleMapper.toChannel(stock))
  }

  @Test
  fun `a style with every part unset follows nothing`() {
    val unset = RawCaptionStyle(false, 1f, null, null, null, null)
    assertNull(SystemCaptionStyleMapper.toChannel(unset))
  }

  @Test
  fun `captions switched on follow the style as reported`() {
    val style = SystemCaptionStyleMapper.toChannel(stock.copy(enabled = true))!!
    assertEquals(1.0, style["textScale"])
    assertEquals(white, style["textColor"])
    assertEquals(black, style["backgroundColor"])
    assertEquals("none", style["edge"])
    assertEquals(black, style["edgeColor"])
  }

  @Test
  fun `captions off follow only what differs from the stock style`() {
    val style = SystemCaptionStyleMapper.toChannel(stock.copy(textColor = yellow, edgeType = 1))!!
    assertEquals(setOf("textColor", "edge"), style.keys)
    assertEquals(yellow, style["textColor"])
    assertEquals("outline", style["edge"])
  }

  @Test
  fun `a font scale other than one is followed even with captions off`() {
    val style = SystemCaptionStyleMapper.toChannel(stock.copy(fontScale = 1.5f))!!
    assertEquals(mapOf<String, Any>("textScale" to 1.5), style)
  }

  @Test
  fun `a part the style leaves unset is left out`() {
    val style = SystemCaptionStyleMapper.toChannel(
      RawCaptionStyle(true, 2f, textColor = yellow, backgroundColor = null, edgeType = null, edgeColor = null),
    )!!
    assertEquals(setOf("textScale", "textColor"), style.keys)
  }

  @Test
  fun `raised depressed and drop shadow edges are one shadow, unknown edges are left out`() {
    for (type in listOf(2, 3, 4)) {
      assertEquals("shadow", SystemCaptionStyleMapper.toChannel(stock.copy(edgeType = type))!!["edge"])
    }
    assertNull(SystemCaptionStyleMapper.toChannel(stock.copy(edgeType = 9)))
  }

  @Test
  fun `a nonsense font scale is ignored`() {
    for (scale in listOf(0f, -1f, Float.NaN, Float.POSITIVE_INFINITY)) {
      assertNull(SystemCaptionStyleMapper.toChannel(stock.copy(fontScale = scale)))
    }
  }
}
