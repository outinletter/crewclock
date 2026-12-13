package com.addvalue.crewclock

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Alarm
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.*
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier

class MainActivity : ComponentActivity() {
    private lateinit var store: AppStore
    private val importer = Importer()
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { store.publish() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        store = AppStore.get(this)
        open(intent)
        if (Build.VERSION.SDK_INT >= 33 && savedInstanceState == null) permission.launch(Manifest.permission.POST_NOTIFICATIONS)
        setContent {
            CrewTheme(store.settings.appearance) {
                val tabs = listOf("Briefing" to Icons.Filled.Flight, "Roster" to Icons.Filled.CalendarMonth,
                    "Alarms" to Icons.Filled.Alarm, "Settings" to Icons.Filled.Settings)
                // Recompose every label when the in-app language changes.
                key(store.settings.language) {
                    Scaffold(bottomBar = {
                        NavigationBar {
                            tabs.forEachIndexed { i, (title, icon) ->
                                NavigationBarItem(selected = store.tab == i, onClick = { store.tab = i }, icon = { Icon(icon, null) }, label = { Text(L(title)) })
                            }
                        }
                    }) { padding ->
                        val modifier = Modifier.padding(padding)
                        when (store.tab) {
                            0 -> BriefingScreen(store, importer, modifier)
                            1 -> RosterScreen(store, importer, modifier)
                            2 -> AlarmsScreen(store, modifier)
                            else -> SettingsScreen(store, modifier)
                        }
                    }
                    ImportHost(store, importer)
                    store.notice?.let { message ->
                        AlertDialog(onDismissRequest = { store.notice = null }, title = { Text("CrewClock") }, text = { Text(L(message)) },
                            confirmButton = { TextButton(onClick = { store.notice = null }) { Text(L("OK")) } })
                    }
                }
            }
        }
    }

    private fun open(intent: Intent) {
        val tab = intent.getIntExtra("tab", -1)
        if (tab >= 0) store.tab = tab
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        open(intent)
    }

    override fun onResume() {
        super.onResume()
        store.refresh()
    }

    /** Opening the app again starts from the current flight. */
    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) store.selectedFlightID = null
    }
}
