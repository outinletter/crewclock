package com.addvalue.crewclock

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The same values as Theme.swift. */
data class CrewColors(
    val blue: Color, val blueSoft: Color, val background: Color, val card: Color,
    val ink: Color, val muted: Color, val mint: Color, val mintSoft: Color, val ground: Color,
)

private fun rgb(r: Double, g: Double, b: Double) = Color(r.toFloat(), g.toFloat(), b.toFloat())
val LightColors = CrewColors(rgb(0.16, 0.38, 0.76), rgb(0.86, 0.92, 1.0), rgb(0.957, 0.969, 0.992), Color.White, rgb(0.11, 0.17, 0.27), rgb(0.29, 0.35, 0.43), rgb(0.18, 0.62, 0.54), rgb(0.88, 0.96, 0.94), rgb(0.62, 0.71, 0.84))
val DarkColors = CrewColors(rgb(0.36, 0.64, 1.0), rgb(0.10, 0.23, 0.37), rgb(0.04, 0.10, 0.18), rgb(0.07, 0.16, 0.27), rgb(0.89, 0.93, 0.97), rgb(0.62, 0.70, 0.78), rgb(0.17, 0.72, 0.64), rgb(0.08, 0.25, 0.24), rgb(0.37, 0.47, 0.58))

val Sand = rgb(0.80, 0.69, 0.45)
val Orange = Color(0xFFFF9500)

val LocalCrew = staticCompositionLocalOf { LightColors }

@Composable
fun CrewTheme(appearance: String, content: @Composable () -> Unit) {
    val dark = when (appearance) { "Dark" -> true; "Light" -> false; else -> isSystemInDarkTheme() }
    val c = if (dark) DarkColors else LightColors
    val base = if (dark) darkColorScheme() else lightColorScheme()
    CompositionLocalProvider(LocalCrew provides c) {
        MaterialTheme(
            colorScheme = base.copy(primary = c.blue, background = c.background, surface = c.card, surfaceContainer = c.card,
                secondaryContainer = c.blueSoft, onBackground = c.ink, onSurface = c.ink, onSurfaceVariant = c.muted),
            content = content,
        )
    }
}

@Composable
fun CrewCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier.fillMaxWidth(), shape = RoundedCornerShape(24.dp), color = LocalCrew.current.card) {
        Column(Modifier.padding(16.dp), content = content)
    }
}

@Composable
fun SectionLabel(text: String, color: Color = LocalCrew.current.muted) =
    Text(text.uppercase(), fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp, color = color)
