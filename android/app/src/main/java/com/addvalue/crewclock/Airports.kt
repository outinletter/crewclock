package com.addvalue.crewclock

import android.content.Context
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

object Airports {
    private var zones: Map<String, String> = emptyMap()
    private var coords: Map<String, Pair<Double, Double>> = emptyMap()

    fun load(context: Context) {
        fun read(name: String) = Json.parseToJsonElement(context.assets.open(name).bufferedReader().readText()).jsonObject
        zones = read("airport_timezones.json").mapValues { it.value.jsonPrimitive.content }
        coords = runCatching {
            read("airport_coords.json").mapNotNull { (code, v) ->
                val a = v as? JsonArray ?: return@mapNotNull null
                code to (a.jsonArray[0].jsonPrimitive.content.toDouble() to a.jsonArray[1].jsonPrimitive.content.toDouble())
            }.toMap()
        }.getOrDefault(emptyMap())
    }

    fun zone(code: String): String? = zones[code.uppercase()]

    /** Arrival, or departure plus a block estimated from the great-circle distance (same rule as iOS). */
    fun estimatedEnd(f: Flight): Long {
        f.arrival?.let { return it }
        val a = coords[f.from]; val b = coords[f.to]
        if (a == null || b == null) return f.departure + 14 * 3_600_000L
        val r = Math.PI / 180
        val h = sin((b.first - a.first) * r / 2).pow(2) + cos(a.first * r) * cos(b.first * r) * sin((b.second - a.second) * r / 2).pow(2)
        val km = 2 * 6371 * asin(min(1.0, sqrt(h)))
        return f.departure + (min(20.0, maxOf(1.5, km / 800 + 1)) * 3_600_000).toLong()
    }
}
