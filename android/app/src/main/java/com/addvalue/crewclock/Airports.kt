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
    private var cities: Map<String, String> = emptyMap()
    /** Land polygons as [lon, lat] pairs for the statistics map. */
    var land: List<List<Pair<Double, Double>>> = emptyList()
        private set

    fun load(context: Context) {
        if (zones.isNotEmpty()) return
        fun read(name: String) = Json.parseToJsonElement(context.assets.open(name).bufferedReader().readText())
        zones = read("airport_timezones.json").jsonObject.mapValues { it.value.jsonPrimitive.content }
        cities = runCatching { read("airport_cities.json").jsonObject.mapValues { it.value.jsonPrimitive.content } }.getOrDefault(emptyMap())
        fun pair(a: JsonArray) = a[0].jsonPrimitive.content.toDouble() to a[1].jsonPrimitive.content.toDouble()
        coords = runCatching { read("airport_coords.json").jsonObject.mapValues { pair(it.value.jsonArray) } }.getOrDefault(emptyMap())
        land = runCatching { read("world_land.json").jsonArray.map { p -> p.jsonArray.map { pair(it.jsonArray) } } }.getOrDefault(emptyList())
    }

    fun zone(code: String): String? = zones[code.uppercase()]
    fun city(code: String): String? = cities[code.uppercase()]
    /** (latitude, longitude) */
    fun point(code: String): Pair<Double, Double>? = coords[code.uppercase()]

    fun km(a: String, b: String): Double {
        val p = point(a) ?: return 0.0
        val q = point(b) ?: return 0.0
        val r = Math.PI / 180
        val h = sin((q.first - p.first) * r / 2).pow(2) + cos(p.first * r) * cos(q.first * r) * sin((q.second - p.second) * r / 2).pow(2)
        return 2 * 6371 * asin(min(1.0, sqrt(h)))
    }

    /** Arrival, or departure plus a block estimated from the great-circle distance (same rule as iOS). */
    fun estimatedEnd(f: Flight): Long {
        f.arrival?.let { return it }
        if (point(f.from) == null || point(f.to) == null) return f.departure + 14 * 3_600_000L
        return f.departure + (min(20.0, maxOf(1.5, km(f.from, f.to) / 800 + 1)) * 3_600_000).toLong()
    }
}
