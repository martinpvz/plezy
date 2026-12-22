package com.edde746.plezy

import android.content.Context
import android.util.Log
import android.view.accessibility.CaptioningManager
import com.edde746.plezy.shared.RawCaptionStyle
import com.edde746.plezy.shared.SystemCaptionStyleMapper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Answers `com.plezy/caption_style`'s `getStyle` with the system's caption style (Settings > Accessibility >
 * Captions: also Android TV and Fire TV), or null where the user never set one up ([SystemCaptionStyleMapper]).
 *
 * Read when Dart asks (the player opening a video, the subtitle styling page), never at startup, and not
 * observed: a change shows the next time a video opens.
 */
internal class SystemCaptionStyleChannel(private val context: Context) {
  companion object {
    private const val TAG = "SystemCaptionStyle"
    private const val CHANNEL = "com.plezy/caption_style"
  }

  fun attach(messenger: BinaryMessenger) {
    MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onMethodCall)
  }

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "getStyle" -> result.success(readStyle())
      else -> result.notImplemented()
    }
  }

  private fun readStyle(): Map<String, Any>? = try {
    val captioning = context.getSystemService(Context.CAPTIONING_SERVICE) as? CaptioningManager
    captioning?.let {
      val style = it.userStyle
      SystemCaptionStyleMapper.toChannel(
        RawCaptionStyle(
          enabled = it.isEnabled,
          fontScale = it.fontScale,
          textColor = style.foregroundColor.takeIf { style.hasForegroundColor() },
          backgroundColor = style.backgroundColor.takeIf { style.hasBackgroundColor() },
          edgeType = style.edgeType.takeIf { style.hasEdgeType() },
          edgeColor = style.edgeColor.takeIf { style.hasEdgeColor() },
        ),
      )
    }
  } catch (e: Exception) {
    Log.w(TAG, "System caption style unavailable", e)
    null
  }
}
