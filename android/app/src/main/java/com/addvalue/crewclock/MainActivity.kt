package com.addvalue.crewclock

import android.Manifest
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Alarm
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier

class MainActivity : ComponentActivity() {
    private lateinit var store: AppStore
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        Lang.load(this)
        Airports.load(this)
        store = AppStore(applicationContext)
        if (Build.VERSION.SDK_INT >= 33) permission.launch(Manifest.permission.POST_NOTIFICATIONS)
        setContent {
            CrewTheme(store.settings.appearance) {
                var tab by rememberSaveable { mutableIntStateOf(0) }
                val tabs = listOf("Briefing" to Icons.Filled.Flight, "Roster" to Icons.Filled.CalendarMonth,
                    "Alarms" to Icons.Filled.Alarm, "Settings" to Icons.Filled.Settings)
                // Recompose every label when the in-app language changes.
                key(store.settings.language) {
                    Scaffold(bottomBar = {
                        NavigationBar {
                            tabs.forEachIndexed { i, (title, icon) ->
                                NavigationBarItem(selected = tab == i, onClick = { tab = i }, icon = { Icon(icon, null) }, label = { Text(L(title)) })
                            }
                        }
                    }) { padding ->
                        val modifier = Modifier.padding(padding)
                        when (tab) {
                            0 -> BriefingScreen(store, modifier)
                            1 -> RosterScreen(store, modifier) { store.selectedFlightID = it.id; tab = 0 }
                            2 -> AlarmsScreen(store, modifier)
                            else -> SettingsScreen(store, modifier)
                        }
                    }
                    store.notice?.let { message ->
                        AlertDialog(onDismissRequest = { store.notice = null }, title = { Text("CrewClock") }, text = { Text(message) },
                            confirmButton = { TextButton(onClick = { store.notice = null }) { Text(L("OK")) } })
                    }
                }
            }
        }
    }

    /** Opening the app again starts from the current flight. */
    override fun onStop() {
        super.onStop()
        store.selectedFlightID = null
    }
}
