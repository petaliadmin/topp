package sn.topp.app

import android.Manifest
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Ouvre à Flutter ce qu'Android ne donne pas par les extensions :
 * autorisation de notifier, réglages de batterie et avis d'arrêt du suivi.
 * Uniquement des API d'Android, sans bibliothèque en plus.
 */
class MainActivity : FlutterActivity() {
    private var notificationAnswer: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(status())
                    "requestNotifications" -> requestNotifications(result)
                    "openBatterySettings" -> result.success(
                        open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)),
                    )
                    "openNotificationSettings" -> result.success(open(notificationSettings()))
                    "setTrackingWanted" -> {
                        TrackingNotice.setWanted(this, call.arguments == true)
                        result.success(null)
                    }
                    "notifyTrackingStopped" -> {
                        TrackingNotice.show(
                            this,
                            call.argument<String>("title") ?: "Topp",
                            call.argument<String>("body") ?: "",
                        )
                        result.success(null)
                    }
                    "cancelTrackingStopped" -> {
                        TrackingNotice.cancel(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun status(): Map<String, Any> {
        val power = getSystemService(PowerManager::class.java)
        return mapOf(
            "sdk" to Build.VERSION.SDK_INT,
            "manufacturer" to Build.MANUFACTURER.orEmpty(),
            "notificationsAllowed" to notificationsAllowed(),
            "batteryOptimized" to !power.isIgnoringBatteryOptimizations(packageName),
        )
    }

    private fun notificationsAllowed(): Boolean =
        getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    /** Android 13 et plus demandent l'accord ; avant, il est donné d'office. */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(notificationsAllowed())
            return
        }
        if (notificationAnswer != null) {
            result.error("busy", "Demande déjà en cours", null)
            return
        }
        notificationAnswer = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        // Les extensions (dont la position) reçoivent aussi leurs réponses.
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATION_REQUEST) return
        notificationAnswer?.success(
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
        )
        notificationAnswer = null
    }

    private fun notificationSettings(): Intent =
        if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            appDetails()
        }

    private fun appDetails(): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))

    /** Certains téléphones n'ont pas la page demandée : on ouvre celle de l'appli. */
    private fun open(intent: Intent): Boolean =
        try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            try {
                startActivity(appDetails())
                true
            } catch (_: ActivityNotFoundException) {
                false
            }
        }

    companion object {
        private const val CHANNEL = "sn.topp.app/system"
        private const val NOTIFICATION_REQUEST = 4201
    }
}
