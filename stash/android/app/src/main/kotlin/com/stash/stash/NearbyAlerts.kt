package com.stash.stash

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.location.Location
import android.net.Uri
import android.os.Build
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import java.util.Calendar
import org.json.JSONArray
import org.json.JSONObject

/**
 * Tells the user when they come near a saved place. Android watches the areas
 * itself and only wakes Stash on arrival, so nothing runs in between. The list
 * and the position never leave the phone.
 */
object NearbyAlerts {
    const val OPEN = "com.stash.stash.NEARBY"
    const val SPOT = "spot"
    private const val CHANNEL = "nearby"
    private const val RADIUS = 500f // metres
    private const val WEEK = 7 * 24 * 60 * 60 * 1000L
    private const val PER_DAY = 3

    private fun prefs(context: Context) =
        context.getSharedPreferences("nearby_alerts", Context.MODE_PRIVATE)

    private fun spots(context: Context): List<JSONObject> {
        val all = JSONArray(prefs(context).getString("spots", "[]"))
        return (0 until all.length()).map { all.getJSONObject(it) }
    }

    /** Watches [spots], or the ones from last time when null. */
    @SuppressLint("MissingPermission") // refused permissions end in the catch
    fun watch(context: Context, spots: String?, done: (Boolean) -> Unit) {
        if (spots != null) prefs(context).edit().putString("spots", spots).apply()
        val client = LocationServices.getGeofencingClient(context)
        val arrive = PendingIntent.getBroadcast(
            context, 0, Intent(context, NearbyReceiver::class.java),
            // Android writes the place into it, so it cannot be immutable.
            PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0),
        )
        client.removeGeofences(arrive).addOnCompleteListener {
            try {
                val areas = spots(context).map {
                    Geofence.Builder()
                        .setRequestId(it.getString("id"))
                        .setCircularRegion(it.getDouble("lat"), it.getDouble("lng"), RADIUS)
                        .setExpirationDuration(Geofence.NEVER_EXPIRE)
                        .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER)
                        .setNotificationResponsiveness(60_000)
                        .build()
                }
                if (areas.isEmpty()) return@addOnCompleteListener done(true)
                val request = GeofencingRequest.Builder()
                    .setInitialTrigger(0) // not for where the user already is
                    .addGeofences(areas)
                    .build()
                client.addGeofences(request, arrive).addOnCompleteListener { done(it.isSuccessful) }
            } catch (_: SecurityException) {
                done(false)
            }
        }
    }

    fun arrived(context: Context, event: GeofencingEvent) {
        if (event.hasError()) return
        val ids = event.triggeringGeofences.orEmpty().map { it.requestId }.toSet()
        val prefs = prefs(context)
        val now = System.currentTimeMillis()
        val clock = Calendar.getInstance()
        if (clock.get(Calendar.HOUR_OF_DAY) !in 8..21) return // let people sleep
        val today = "${clock.get(Calendar.YEAR)}-${clock.get(Calendar.DAY_OF_YEAR)}"
        val sent = if (prefs.getString("day", "") == today) prefs.getInt("sent", 0) else 0
        if (sent >= PER_DAY) return

        fun away(spot: JSONObject): Float? = event.triggeringLocation?.let {
            val metres = FloatArray(1)
            Location.distanceBetween(
                it.latitude, it.longitude, spot.getDouble("lat"), spot.getDouble("lng"), metres,
            )
            metres[0]
        }
        val spot = spots(context)
            .filter { it.getString("id") in ids }
            .filter { now - prefs.getLong("told_${it.getString("id")}", 0) > WEEK }
            .minByOrNull { away(it) ?: 0f } ?: return
        if (!notify(context, spot, away(spot))) return
        prefs.edit()
            .putLong("told_${spot.getString("id")}", now)
            .putString("day", today)
            .putInt("sent", sent + 1)
            .apply()
    }

    private fun notify(context: Context, spot: JSONObject, metres: Float?): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return false
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Nearby places", NotificationManager.IMPORTANCE_HIGH)
                    .apply { enableVibration(true) },
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        val id = spot.getString("id")
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            context, id.hashCode(),
            Intent(context, MainActivity::class.java)
                .setAction(OPEN)
                .putExtra(SPOT, id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            flags,
        )
        val directions = PendingIntent.getActivity(
            context, id.hashCode(),
            Intent(
                Intent.ACTION_VIEW,
                Uri.parse(
                    "https://www.google.com/maps/dir/?api=1&destination=" +
                        "${spot.getDouble("lat")},${spot.getDouble("lng")}",
                ),
            ),
            flags,
        )
        val from = spot.getString("from")
        // A rough position can be far off, so only say a distance that helps.
        val near = if (metres == null || metres > 1000) "close by"
            else "${maxOf(50, Math.round(metres / 50) * 50)} m away"
        manager.notify(
            id.hashCode(),
            builder
                .setSmallIcon(R.drawable.ic_stat_stash)
                .setColor(0xFF14170F.toInt())
                .setContentTitle("${spot.getString("name")} is $near")
                .setContentText(if (from.isEmpty()) "You saved this place" else "From \u201c$from\u201d")
                .setCategory(Notification.CATEGORY_RECOMMENDATION)
                .setAutoCancel(true)
                .setContentIntent(open)
                .addAction(Notification.Action.Builder(null, "Directions", directions).build())
                .build(),
        )
        return true
    }
}

class NearbyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            // Android forgets the areas when the phone restarts.
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                val pending = goAsync()
                NearbyAlerts.watch(context, null) { pending.finish() }
            }
            else -> GeofencingEvent.fromIntent(intent)?.let { NearbyAlerts.arrived(context, it) }
        }
    }
}
