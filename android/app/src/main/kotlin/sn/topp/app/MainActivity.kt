package sn.topp.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Ouvre à Flutter ce qu'Android ne donne pas par les extensions :
 * autorisation de notifier, réglages de batterie, avis d'arrêt du suivi,
 * et crée les canaux des alertes poussées. Uniquement des API d'Android.
 */
class MainActivity : FlutterActivity() {
    private var notificationAnswer: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannels()
    }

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
        // Les extensions (position, Firebase) reçoivent aussi leurs réponses.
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

    /**
     * Trois canaux, un par gravité. Le serveur choisit le canal de chaque
     * alerte ; l'utilisateur peut régler chacun dans les paramètres Android
     * (par exemple couper les infos de batterie sans perdre les vols).
     */
    private fun createAlertChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val alarm = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val urgent = NotificationChannel(
            "topp_urgent", "Urgences (vol, SOS, nuit)", NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Sonne fort, même la nuit : vol, appel au secours, sortie de nuit."
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM), alarm)
        }
        val alerts = NotificationChannel(
            "topp_alertes", "Alertes", NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Sortie de zone, retard, animal isolé ou immobile, boîtier muet."
            enableVibration(true)
        }
        val infos = NotificationChannel(
            "topp_infos", "Informations", NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Arrivées et batterie faible."
        }
        manager.createNotificationChannels(listOf(urgent, alerts, infos))
    }

    companion object {
        private const val CHANNEL = "sn.topp.app/system"
        private const val NOTIFICATION_REQUEST = 4201
    }
}
