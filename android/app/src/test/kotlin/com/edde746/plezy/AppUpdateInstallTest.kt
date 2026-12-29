package com.edde746.plezy

import android.app.Activity
import android.content.pm.PackageInfo
import android.content.pm.Signature
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Two installs, or an install and a cancel, that meet halfway (`AppUpdateChannel.install`). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class AppUpdateInstallTest {
  private class Messenger : BinaryMessenger {
    lateinit var handler: BinaryMessenger.BinaryMessageHandler

    override fun send(channel: String, message: ByteBuffer?) = Unit
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) = Unit
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
      this.handler = requireNotNull(handler)
    }
  }

  private val messenger = Messenger()
  private lateinit var activity: Activity
  private lateinit var apk: File

  private val sessions get() = activity.packageManager.packageInstaller.mySessions

  @Before
  @Suppress("DEPRECATION")
  fun setUp() {
    activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val key = arrayOf(Signature("30"))
    val manager = shadowOf(activity.packageManager)
    manager.getInternalMutablePackageInfo(activity.packageName).apply {
      versionCode = 160
      signatures = key
    }
    apk = File(activity.cacheDir, "kinora-161.apk").apply { writeBytes(ByteArray(2 shl 20)) }
    manager.setPackageArchiveInfo(
      apk.path,
      PackageInfo().apply {
        packageName = activity.packageName
        versionCode = 161
        signatures = key
      }
    )
    AppUpdateChannel(activity).attach(messenger)
  }

  /** What Dart hears, in order; empty while the call is pending. */
  private fun call(method: String, vararg arguments: Pair<String, Any>): List<Any?> {
    val answers = mutableListOf<Any?>()
    val message = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, mapOf(*arguments)))
    message.rewind()
    messenger.handler.onMessage(message) { reply ->
      reply!!.rewind()
      answers += StandardMethodCodec.INSTANCE.decodeEnvelope(reply)
    }
    return answers
  }

  private fun install() = call("install", "path" to apk.path)

  /** Lets the copying thread end and delivers what it posted. */
  private fun settle() {
    repeat(20) {
      Thread.sleep(25)
      shadowOf(Looper.getMainLooper()).idle()
    }
  }

  @Test
  fun aSecondInstallTakesOverAndKeepsItsOwnSession() {
    val first = install()
    val second = install()
    assertEquals(listOf("aborted"), first)
    settle()
    assertEquals(listOf("aborted"), first)
    assertEquals(emptyList<Any?>(), second)
    assertEquals(1, sessions.size)
  }

  @Test
  fun aCancelLeavesNothingBehind() {
    val pending = install()
    assertEquals(listOf<Any?>(null), call("cancelInstall"))
    settle()
    assertEquals(listOf("aborted"), pending)
    assertEquals(0, sessions.size)

    val late = install()
    settle()
    assertEquals(1, sessions.size)
    call("cancelInstall")
    assertEquals(listOf("aborted"), late)
    assertEquals(0, sessions.size)
  }
}
