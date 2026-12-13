package com.addvalue.crewclock

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The full-screen ringing alarm: label, Stop and Snooze. */
class AlarmActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val id = intent.getStringExtra("id") ?: return finish()
        val label = intent.getStringExtra("label") ?: ""
        val store = AppStore.get(this)
        val interval = store.intervals.any { it.id == id }
        setContent {
            CrewTheme("Dark") {
                Column(Modifier.fillMaxSize().background(LocalCrew.current.background).safeDrawingPadding().padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Text(Fmt.time(System.currentTimeMillis(), store.deviceZone), fontSize = 72.sp, fontWeight = FontWeight.Black, color = Color.White)
                    Spacer(Modifier.height(12.dp))
                    Text(L(label.ifEmpty { "Personal alarm" }), fontSize = 24.sp, textAlign = TextAlign.Center, color = Color.White)
                    Spacer(Modifier.height(48.dp))
                    Button(onClick = { Alarms.stop(this@AlarmActivity, id); finish() }, modifier = Modifier.fillMaxWidth().height(64.dp)) {
                        Text(L("Stop"), fontSize = 20.sp)
                    }
                    if (!interval) {
                        Spacer(Modifier.height(16.dp))
                        OutlinedButton(onClick = { Alarms.snooze(this@AlarmActivity, id, label); finish() }, modifier = Modifier.fillMaxWidth().height(64.dp)) {
                            Text(L("Snooze 5 min"), fontSize = 20.sp)
                        }
                    }
                }
            }
        }
    }
}
