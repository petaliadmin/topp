package sn.topp.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannels()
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
}
