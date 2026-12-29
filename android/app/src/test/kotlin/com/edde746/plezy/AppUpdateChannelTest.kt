package com.edde746.plezy

import android.content.pm.PackageInstaller
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AppUpdateChannelTest {
  private val arm64 = listOf("arm64-v8a")
  private val arm32 = listOf("armeabi-v7a", "armeabi")

  @Test
  fun a32BitBuildOnA64BitDeviceKeepsGettingThe32BitOne() {
    assertEquals("armeabi-v7a", AppUpdateChannel.runningAbi("/data/app/x/lib/arm", false, arm64, arm32))
    assertEquals("arm64-v8a", AppUpdateChannel.runningAbi("/data/app/x/lib/arm64", true, arm64, arm32))
  }

  @Test
  fun theProcessDecidesWhenTheLibraryDirectoryDoesNot() {
    assertEquals("armeabi-v7a", AppUpdateChannel.runningAbi(null, false, arm64, arm32))
    assertEquals("arm64-v8a", AppUpdateChannel.runningAbi("/data/app/x/lib", true, arm64, arm32))
    assertNull(AppUpdateChannel.runningAbi(null, true, emptyList(), arm32))
  }

  @Test
  fun installerStatusesMapToTheirNames() {
    val names = mapOf(
      PackageInstaller.STATUS_SUCCESS to "success",
      PackageInstaller.STATUS_FAILURE to "failed",
      PackageInstaller.STATUS_FAILURE_ABORTED to "aborted",
      PackageInstaller.STATUS_FAILURE_BLOCKED to "blocked",
      PackageInstaller.STATUS_FAILURE_CONFLICT to "conflict",
      PackageInstaller.STATUS_FAILURE_INCOMPATIBLE to "incompatible",
      PackageInstaller.STATUS_FAILURE_INVALID to "invalid",
      PackageInstaller.STATUS_FAILURE_STORAGE to "storage"
    )
    for ((status, name) in names) assertEquals(name, AppUpdateChannel.statusName(status))
  }

  @Test
  fun onlyANewerApkOfThisAppWithTheSameKeyIsInstalled() {
    fun check(name: String? = "com.kinora.app", code: Long = 161, signers: Set<String> = setOf("key")) = AppUpdateChannel.rejection(name, code, signers, "com.kinora.app", 160, setOf("key"))

    assertNull(check())
    assertEquals("invalid", check(name = "com.example.other"))
    assertEquals("invalid", check(code = 160))
    assertEquals("invalid", check(code = 159))
    assertEquals("conflict", check(signers = setOf("other")))
    assertEquals("conflict", check(signers = emptySet()))
  }
}
