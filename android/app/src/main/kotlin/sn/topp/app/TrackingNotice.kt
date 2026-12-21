package sn.topp.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Avis « le suivi s'est arrêté ». Toucher l'avis ouvre Topp, qui reprend
 * le suivi si la personne l'avait démarré.
 */
object TrackingNotice {
    private const val PREFS = "topp_suivi"
    private const val WANTED = "wanted"
    private const val CHANNEL_ID = "topp_suivi_arrete"
    private const val NOTICE_ID = 4202

    fun setWanted(context: Context, wanted: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(WANTED, wanted).apply()
    }

    fun isWanted(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(WANTED, false)

    fun show(context: Context, title: String, body: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Arrêt du suivi",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply { description = "Prévient quand Topp ne suit plus ce téléphone." },
            )
        }
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        val notice = builder
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(0xFF24307A.toInt())
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(NOTICE_ID, notice)
        } catch (_: SecurityException) {
            // Notifications refusées entre-temps : rien à afficher.
        }
    }

    fun cancel(context: Context) {
        context.getSystemService(NotificationManager::class.java).cancel(NOTICE_ID)
    }
}
