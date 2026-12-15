package sn.topp.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Après un redémarrage ou une mise à jour, Android interdit de relancer
 * le GPS sans que la personne ouvre l'application. Topp la prévient donc.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val body = when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED ->
                "Le téléphone a redémarré. Touchez ici pour reprendre le suivi."
            Intent.ACTION_MY_PACKAGE_REPLACED ->
                "Topp a été mis à jour. Touchez ici pour reprendre le suivi."
            else -> return
        }
        if (!TrackingNotice.isWanted(context)) return
        TrackingNotice.show(context, "Topp ne suit plus ce téléphone", body)
    }
}
