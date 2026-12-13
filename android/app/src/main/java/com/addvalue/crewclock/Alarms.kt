package com.addvalue.crewclock

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import androidx.core.app.NotificationCompat
import kotlinx.serialization.json.Json
import java.io.File

/** AlarmKit's counterpart: exact alarm-clock alarms that ring until dismissed. */
object Alarms {
    private const val CHANNEL = "alarms"

    private fun pending(context: Context, id: String, label: String): PendingIntent {
        val intent = Intent(context, AlarmReceiver::class.java).setAction(id).putExtra("label", label)
        return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun sync(context: Context, previous: List<AlarmRecord>, next: List<AlarmRecord>) {
        val manager = context.getSystemService(AlarmManager::class.java)
        previous.forEach { manager.cancel(pending(context, it.id, it.label)) }
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        next.filter { it.active && it.time > System.currentTimeMillis() }.forEach {
            runCatching { manager.setAlarmClock(AlarmManager.AlarmClockInfo(it.time, open), pending(context, it.id, it.label)) }
        }
    }

    fun ring(context: Context, id: String, label: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Alarms", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(sound, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            enableVibration(true)
        })
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("CrewClock").setContentText(label)
            .setCategory(NotificationCompat.CATEGORY_ALARM).setPriority(NotificationCompat.PRIORITY_MAX)
            .setContentIntent(open).setFullScreenIntent(open, true).setAutoCancel(true)
            .build()
        notification.flags = notification.flags or android.app.Notification.FLAG_INSISTENT
        runCatching { manager.notify(id.hashCode(), notification) }
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Lang.load(context)
        Alarms.ring(context, intent.action ?: return, L(intent.getStringExtra("label") ?: "Personal alarm"))
    }
}

/** Alarms are cleared by a reboot or an update; book them again from the saved state. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val json = Json { ignoreUnknownKeys = true }
        val state = runCatching { json.decodeFromString<PersistedState>(File(context.filesDir, "crewclock_state.json").readText()) }.getOrNull() ?: return
        Alarms.sync(context, emptyList(), state.alarms)
    }
}
