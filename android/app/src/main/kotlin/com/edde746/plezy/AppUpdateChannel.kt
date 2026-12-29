package com.edde746.plezy

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Kinora's in-app updater (`lib/kinora/update/`): what is installed, whether
 * installs are allowed, and installing a downloaded APK over this one.
 */
internal class AppUpdateChannel(private val activity: Activity) {
  companion object {
    private const val CHANNEL = "com.plezy/app_update"
    private const val TAG = "AppUpdateChannel"
    private const val APK_MIME = "application/vnd.android.package-archive"

    /** The channel that is waiting for [AppUpdateReceiver]. */
    private var active: AppUpdateChannel? = null

    fun onStatus(intent: Intent) {
      active?.handleStatus(intent)
    }

    /** `KInstallStatus` in Dart for a `PackageInstaller` status. */
    fun statusName(status: Int): String = when (status) {
      PackageInstaller.STATUS_SUCCESS -> "success"
      PackageInstaller.STATUS_FAILURE_ABORTED -> "aborted"
      PackageInstaller.STATUS_FAILURE_BLOCKED -> "blocked"
      PackageInstaller.STATUS_FAILURE_CONFLICT -> "conflict"
      PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "incompatible"
      PackageInstaller.STATUS_FAILURE_INVALID -> "invalid"
      PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
      else -> "failed"
    }

    /**
     * The ABI of the installed APK, from its native library directory
     * (`…/lib/arm64`) or else from the running process: a 64-bit TV running the
     * 32-bit build has to keep getting that one. Null when neither tells.
     */
    fun runningAbi(nativeLibraryDir: String?, is64Bit: Boolean, abis64: List<String>, abis32: List<String>): String? = when (nativeLibraryDir?.substringAfterLast('/')) {
      "arm64" -> "arm64-v8a"
      "arm" -> "armeabi-v7a"
      "x86_64" -> "x86_64"
      "x86" -> "x86"
      else -> (if (is64Bit) abis64 else abis32).firstOrNull()
    }

    /** Why a downloaded APK must not be installed over this app, or null. */
    fun rejection(
      packageName: String?,
      versionCode: Long,
      signers: Set<String>,
      installedPackage: String,
      installedVersionCode: Long,
      installedSigners: Set<String>
    ): String? = when {
      packageName != installedPackage -> "invalid"
      versionCode <= installedVersionCode -> "invalid"
      signers.isEmpty() || signers != installedSigners -> "conflict"
      else -> null
    }
  }

  private val main = Handler(Looper.getMainLooper())
  private var pending: MethodChannel.Result? = null

  @Volatile private var sessionId = -1

  fun attach(messenger: BinaryMessenger) {
    active = this
    MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onMethodCall)
  }

  fun dispose() {
    if (active === this) active = null
    pending = null
  }

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    try {
      when (call.method) {
        "info" -> result.success(info())
        "freeSpace" -> result.success(activity.cacheDir.usableSpace)
        "canInstall" -> result.success(canInstall())
        "openInstallSettings" -> result.success(openInstallSettings())
        "install" -> install(File(requireNotNull(call.argument<String>("path"))), result)
        else -> result.notImplemented()
      }
    } catch (error: Exception) {
      Log.w(TAG, "${call.method} failed", error)
      result.error("FAILED", error.message, null)
    }
  }

  private fun installed(flags: Int = 0): PackageInfo = activity.packageManager.getPackageInfo(activity.packageName, flags)

  @Suppress("DEPRECATION")
  private fun versionCode(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else info.versionCode.toLong()

  private fun info(): Map<String, Any?> {
    val installed = installed()
    return mapOf(
      "versionName" to installed.versionName.orEmpty(),
      "versionCode" to versionCode(installed),
      "abi" to runningAbi(
        activity.applicationInfo.nativeLibraryDir,
        Process.is64Bit(),
        Build.SUPPORTED_64_BIT_ABIS.toList(),
        Build.SUPPORTED_32_BIT_ABIS.toList()
      ),
      "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
      "directory" to File(activity.cacheDir, "updates").path,
      "sdk" to Build.VERSION.SDK_INT,
      "amazon" to Build.MANUFACTURER.equals("Amazon", ignoreCase = true)
    )
  }

  @Suppress("DEPRECATION")
  private fun canInstall(): Boolean = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
    activity.packageManager.canRequestPackageInstalls()
  } else {
    Settings.Secure.getInt(activity.contentResolver, Settings.Secure.INSTALL_NON_MARKET_APPS, 0) == 1
  }

  /** The closest settings screen that opens: some Fire TVs lack the exact one. */
  private fun openInstallSettings(): Boolean {
    val screens = buildList {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val source = Uri.parse("package:${activity.packageName}")
        add(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, source))
        add(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES))
      }
      add(Intent(Settings.ACTION_SECURITY_SETTINGS))
      add(Intent(Settings.ACTION_APPLICATION_SETTINGS))
      add(Intent(Settings.ACTION_SETTINGS))
    }
    for (screen in screens) {
      try {
        activity.startActivity(screen)
        return true
      } catch (error: Exception) {
        Log.w(TAG, "Cannot open ${screen.action}", error)
      }
    }
    return false
  }

  @Suppress("DEPRECATION")
  private fun signers(info: PackageInfo): Set<String> {
    val signatures =
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && info.signingInfo != null) {
        info.signingInfo?.apkContentsSigners
      } else {
        info.signatures
      }
    return signatures?.map { it.toCharsString() }?.toSet() ?: emptySet()
  }

  @Suppress("DEPRECATION")
  private fun verify(apk: File): String? {
    val manager = activity.packageManager
    val flags =
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        PackageManager.GET_SIGNING_CERTIFICATES
      } else {
        PackageManager.GET_SIGNATURES
      }
    var archive = manager.getPackageArchiveInfo(apk.path, flags) ?: return "invalid"
    var own = installed(flags)
    // Some releases read no signing info out of an APK file: compare the old way.
    if (signers(archive).isEmpty()) {
      archive = manager.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNATURES) ?: return "invalid"
      own = installed(PackageManager.GET_SIGNATURES)
    }
    return rejection(
      archive.packageName,
      versionCode(archive),
      signers(archive),
      activity.packageName,
      versionCode(own),
      signers(own)
    )
  }

  private fun install(apk: File, result: MethodChannel.Result) {
    pending?.success("aborted")
    pending = result
    val executor = Executors.newSingleThreadExecutor()
    executor.execute {
      try {
        val refused = verify(apk)
        if (refused != null) {
          finish(refused)
        } else {
          commit(apk)
        }
      } catch (error: Exception) {
        Log.w(TAG, "Install session failed, trying Android's installer", error)
        main.post { openInstaller(apk) }
      }
    }
    executor.shutdown()
  }

  private fun commit(apk: File) {
    val installer = activity.packageManager.packageInstaller
    // Sessions a killed process left behind still hold their copy of an APK.
    installer.mySessions.forEach { runCatching { installer.abandonSession(it.sessionId) } }

    val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
    params.setAppPackageName(activity.packageName)
    params.setSize(apk.length())
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
    }

    sessionId = installer.createSession(params)
    try {
      installer.openSession(sessionId).use { session ->
        session.openWrite("kinora.apk", 0, apk.length()).use { out ->
          apk.inputStream().use { it.copyTo(out, 1 shl 16) }
          session.fsync(out)
        }
        val status = Intent(activity, AppUpdateReceiver::class.java)
        // The installer adds its answer to the intent: it has to stay mutable.
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val receiver = PendingIntent.getBroadcast(
          activity,
          sessionId,
          status,
          PendingIntent.FLAG_UPDATE_CURRENT or mutable
        )
        session.commit(receiver.intentSender)
      }
    } catch (error: Exception) {
      runCatching { installer.abandonSession(sessionId) }
      throw error
    }
  }

  private fun openInstaller(apk: File) {
    try {
      val uri = FileProvider.getUriForFile(activity, "com.kinora.app.fileprovider", apk)
      activity.startActivity(
        Intent(Intent.ACTION_VIEW)
          .setDataAndType(uri, APK_MIME)
          .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
      )
      finish("external")
    } catch (error: Exception) {
      Log.w(TAG, "No installer could be opened", error)
      finish("failed")
    }
  }

  @Suppress("DEPRECATION")
  private fun handleStatus(intent: Intent) {
    if (intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) != sessionId) return
    val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
    if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
      val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
      try {
        activity.startActivity(requireNotNull(confirm))
      } catch (error: Exception) {
        Log.w(TAG, "Cannot ask to confirm the install", error)
        finish("failed")
      }
      return
    }
    if (status != PackageInstaller.STATUS_SUCCESS) {
      Log.w(TAG, "Install failed: $status ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
    }
    finish(statusName(status))
  }

  private fun finish(name: String) {
    main.post {
      pending?.success(name)
      pending = null
    }
  }
}

/** Where `PackageInstaller` reports on the session. Not exported. */
class AppUpdateReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    AppUpdateChannel.onStatus(intent)
  }
}
