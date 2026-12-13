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
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/** AlarmKit's counterpart: exact alarm-clock alarms that ring until Stop or Snooze. */
object Alarms {
    private const val PREFS = "alarms"
    const val STOP = "stop"
    const val SNOOZE = "snooze"
    const val FIRE = "fire"

    fun authorized(context: Context): Boolean {
        val manager = context.getSystemService(AlarmManager::class.java)
        val exact = Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()
        return exact && NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun intent(context: Context, action: String, id: String, label: String): PendingIntent {
        val intent = Intent(context, AlarmReceiver::class.java).setAction(action).setData(Uri.parse("crewclock://alarm/" + Uri.encode(id)))
            .putExtra("id", id).putExtra("label", label)
        return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun open(context: Context) =
        PendingIntent.getActivity(context, 1, Intent(context, MainActivity::class.java).putExtra("tab", 2), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun book(context: Context, at: Long, id: String, label: String) {
        val manager = context.getSystemService(AlarmManager::class.java)
        runCatching { manager.setAlarmClock(AlarmManager.AlarmClockInfo(at, open(context)), intent(context, FIRE, id, label)) }
    }

    /** Cancels what was booked before and books every armed future alarm, repeating reminder and snooze. */
    fun sync(context: Context, store: AppStore) {
        val manager = context.getSystemService(AlarmManager::class.java)
        val p = prefs(context)
        p.getStringSet("booked", emptySet())!!.forEach { manager.cancel(intent(context, FIRE, it, "")) }
        val now = System.currentTimeMillis()
        val wanted = HashMap<String, Pair<Long, String>>()
        store.alarms.filter { it.active && it.time > now }.forEach { wanted[it.id] = it.time to it.label }
        store.intervals.filter { it.enabled }.forEach { wanted[it.id] = it.next(now) to it.label }
        val live = store.alarms.filter { it.active }.map { it.id }.toSet()
        val edit = p.edit()
        p.all.keys.filter { it.startsWith("snooze:") }.forEach { key ->
            val id = key.removePrefix("snooze:")
            val at = p.getLong(key, 0)
            if (at > now && id in live) wanted[id] = at to (store.alarms.first { it.id == id }.label) else edit.remove(key)
        }
        wanted.forEach { (id, v) -> book(context, v.first, id, v.second) }
        edit.putStringSet("booked", wanted.keys.toSet()).apply()
    }

    fun snooze(context: Context, id: String, label: String) {
        val at = System.currentTimeMillis() + 5 * AppStore.MINUTE
        prefs(context).edit().putLong("snooze:$id", at).apply()
        cancelNotification(context, id)
        book(context, at, id, label)
    }

    fun stop(context: Context, id: String) {
        prefs(context).edit().remove("snooze:$id").apply()
        cancelNotification(context, id)
        AppStore.get(context).stopped(id)
    }

    private fun cancelNotification(context: Context, id: String) = NotificationManagerCompat.from(context).cancel(id.hashCode())

    private fun channel(context: Context, sound: String): String {
        val id = "alarms_" + sound.ifEmpty { "default" }
        val uri = if (sound == "beep") Uri.parse("android.resource://${context.packageName}/${R.raw.crewclock_beep}")
        else RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(id, L("Alarms"), NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(uri, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            enableVibration(true)
        })
        return id
    }

    fun ring(context: Context, id: String, label: String) {
        val store = AppStore.get(context)
        val interval = store.intervals.any { it.id == id }
        val screen = PendingIntent.getActivity(context, id.hashCode(),
            Intent(context, AlarmActivity::class.java).putExtra("id", id).putExtra("label", label).setData(Uri.parse("crewclock://ring/" + Uri.encode(id))),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = NotificationCompat.Builder(context, channel(context, store.settings.sound))
            .setSmallIcon(R.drawable.ic_stat_alarm)
            .setContentTitle("CrewClock").setContentText(L(label.ifEmpty { "Personal alarm" }))
            .setCategory(NotificationCompat.CATEGORY_ALARM).setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(screen).setFullScreenIntent(screen, true).setOngoing(true)
            .addAction(0, L("Stop"), intent(context, STOP, id, label))
        if (!interval) builder.addAction(0, L("Snooze 5 min"), intent(context, SNOOZE, id, label))
        val notification = builder.build()
        notification.flags = notification.flags or android.app.Notification.FLAG_INSISTENT
        runCatching { NotificationManagerCompat.from(context).notify(id.hashCode(), notification) }
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("id") ?: return
        val label = intent.getStringExtra("label") ?: ""
        AppStore.get(context)
        when (intent.action) {
            Alarms.FIRE -> { Alarms.ring(context, id, label); Surfaces.publish(context, AppStore.get(context)) }
            Alarms.STOP -> Alarms.stop(context, id)
            Alarms.SNOOZE -> Alarms.snooze(context, id, label)
            Surfaces.REFRESH -> AppStore.get(context).publish()
        }
    }
}

/** Alarms are cleared by a reboot or an update; book them again from the saved state. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = AppStore.get(context).publish()
}
