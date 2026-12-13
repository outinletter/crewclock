package com.addvalue.crewclock

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.google.android.gms.tasks.Tasks
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class Importer {
    data class Review(val flights: List<Flight>, val duties: List<Duty>)
    var pickFile by mutableStateOf(false)
    var pickImage by mutableStateOf(false)
    var textSheet by mutableStateOf(false)
    var manual by mutableStateOf(false)
    var review by mutableStateOf<Review?>(null)
    var working by mutableStateOf(false)
}

/** Menu with the ways to add flights. */
@Composable
fun AddRosterMenu(importer: Importer, button: Boolean = false) {
    var open by remember { mutableStateOf(false) }
    Box {
        if (button) Button(onClick = { open = true }) { Text(L("Add Roster")) }
        else IconButton(onClick = { open = true }) { Icon(Icons.Filled.Add, L("Add Roster")) }
        DropdownMenu(open, { open = false }) {
            Text(L("Files and images are read on this device only. Review before saving."), Modifier.padding(horizontal = 16.dp, vertical = 4.dp).widthIn(max = 260.dp),
                fontSize = 12.sp, color = LocalCrew.current.muted)
            listOf<Triple<String, androidx.compose.ui.graphics.vector.ImageVector, () -> Unit>>(
                Triple("Import PDF / ICS calendar", Icons.Filled.NoteAdd) { importer.pickFile = true },
                Triple("Import roster image", Icons.Filled.Image) { importer.pickImage = true },
                Triple("Paste schedule text", Icons.Filled.ContentPaste) { importer.textSheet = true },
                Triple("Enter flight manually", Icons.Filled.Edit) { importer.manual = true },
            ).forEach { (label, icon, run) ->
                DropdownMenuItem(text = { Text(L(label)) }, leadingIcon = { Icon(icon, null) }, onClick = { open = false; run() })
            }
        }
    }
}

/** Pickers, sheets and the progress overlay of the import flow. */
@Composable
fun ImportHost(store: AppStore, importer: Importer) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    fun process(text: String) {
        if (text.isBlank()) return
        val duties = RosterParser.nonFlightDays(text)
        try {
            val flights = try { RosterParser.parse(text) } catch (e: AppError) {
                if (duties.isNotEmpty() && e.message!!.startsWith("No dated flights")) emptyList() else throw e
            }
            importer.review = Importer.Review(flights, duties)
        } catch (e: Exception) { store.notice = L(e.message ?: "Error") }
    }
    fun load(read: () -> String) {
        importer.working = true
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching(read) }
            importer.working = false
            result.onSuccess { process(it) }.onFailure { store.notice = L(it.message ?: "Error") }
        }
    }
    val file = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> if (uri != null) load { RosterOCR.file(context, uri) } }
    val image = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> if (uri != null) load { RosterOCR.image(context, uri) } }
    LaunchedEffect(importer.pickFile) {
        if (importer.pickFile) { importer.pickFile = false; file.launch(arrayOf("application/pdf", "text/*", "application/ics", "application/octet-stream")) }
    }
    LaunchedEffect(importer.pickImage) {
        if (importer.pickImage) { importer.pickImage = false; image.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    }

    if (importer.textSheet) {
        var text by remember { mutableStateOf("") }
        EditorSheet(L("Paste roster"), { importer.textSheet = false }, "Preview", { process(text) }) {
            OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().heightIn(min = 220.dp), label = { Text(L("Roster text")) })
            Footer(L("Flight lines: 2026-11-02 KE955 ICN IST 13:55\nOptional arrival: 2026-11-02 20:05. All times are airport-local."))
        }
    }
    if (importer.manual) FlightEditorSheet(store, null) { importer.manual = false }
    importer.review?.let { review ->
        val c = LocalCrew.current
        EditorSheet(L("Review roster changes"), { importer.review = null }, "Confirm", { store.importFlights(review.flights, review.duties.ifEmpty { null }) }) {
            Footer(LF("%lld flights · %lld non-flight entries. Matching dated routes will be updated; other existing flights are retained. Confirm airport-local times before scheduling.",
                review.flights.size, review.duties.size))
            SectionLabel(L("Flights"))
            review.flights.forEach { f ->
                CrewCard {
                    Text("${L(store.importChange(f))} · ${Fmt.ymd(f.departure, store.zone(f.from))} ${f.number} ${f.from} → ${f.to}", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.ink)
                    runCatching { store.matchingFlight(f) }.getOrNull()?.let { Text(L("Before: ") + store.timesText(it), fontSize = 12.sp, color = c.muted) }
                    Text(L("After: ") + store.timesText(f), fontSize = 12.sp, color = c.muted)
                }
            }
            if (review.duties.isNotEmpty()) {
                SectionLabel(L("Non-flight days"))
                CrewCard {
                    review.duties.forEach {
                        Row { Text(it.date, Modifier.weight(1f), fontSize = 13.sp, color = c.ink); Text("${L(it.category)} · ${it.label}", fontSize = 13.sp, color = c.muted) }
                    }
                }
            }
        }
    }
    if (importer.working) Dialog(onDismissRequest = {}) {
        Surface(shape = MaterialTheme.shapes.large) {
            Row(Modifier.padding(24.dp), verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(24.dp)); Spacer(Modifier.width(16.dp)); Text(L("Reading roster…"))
            }
        }
    }
}

/** Reads roster files and images on the device. Calendar cells are kept apart by their geometry. */
object RosterOCR {
    private class Line(val text: String, val left: Float, val midY: Float, val top: Float)

    private fun recognize(client: TextRecognizer, bitmap: Bitmap): List<Line> {
        val result = Tasks.await(client.process(InputImage.fromBitmap(bitmap, 0)))
        return result.textBlocks.flatMap { it.lines }.mapNotNull { line ->
            val box = line.boundingBox ?: return@mapNotNull null
            Line(line.text.trim(), box.left.toFloat(), box.exactCenterY(), box.top.toFloat())
        }
    }

    /** One recognizer for every cell: creating it loads the model again. */
    fun calendar(image: Bitmap): String {
        val client = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try { return read(client, image) } finally { client.close() }
    }

    private fun read(client: TextRecognizer, image: Bitmap): String {
        val lines = recognize(client, image)
        val months = RosterParser.months.joinToString("|")
        val title = lines.firstOrNull { Regex("^($months)\\s+20[0-9]{2}$", RegexOption.IGNORE_CASE).matches(it.text) }?.text
            ?: throw AppError("Month and year were not recognized. Choose a full, clear monthly roster image.")
        val anchors = lines.filter { Regex("^(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\\s+[0-9]{1,2}$", RegexOption.IGNORE_CASE).matches(it.text) }
        if (anchors.size < 28) throw AppError("Calendar dates are incomplete. Choose the full monthly roster.")
        val width = image.width.toFloat()
        val height = image.height.toFloat()
        val xs = anchors.map { it.left }.sorted()
        val left = xs.first() - 0.008f * width
        val column = (xs.last() - xs.first()) / 6
        val output = mutableListOf(title)
        for (anchor in anchors.sortedBy { it.text.substringAfterLast(' ').toIntOrNull() ?: 0 }) {
            val index = Math.floor(((anchor.left - left) / column).toDouble()).toInt()
            val nextRow = anchors.filter { it.midY > anchor.midY + 0.04f * height }.minOfOrNull { it.midY } ?: height
            val x = maxOf(0f, left + index * column).toInt()
            val y = (anchor.midY + 0.006f * height).toInt()
            val w = minOf(column, width - x).toInt()
            val h = (nextRow - 0.015f * height).toInt() - y
            output.add(anchor.text)
            if (w <= 0 || h <= 0 || y + h > image.height) continue
            val cell = Bitmap.createBitmap(image, x, y, w, h)
            val large = Bitmap.createScaledBitmap(cell, w * 3, h * 3, true)
            output.addAll(recognize(client, large).sortedBy { it.top }.map { it.text })
        }
        return output.joinToString("\n")
    }

    fun image(context: Context, uri: Uri): String {
        fun unreadable(): Nothing = throw AppError("Unable to read the selected image.")
        val bitmap = if (Build.VERSION.SDK_INT >= 28) {
            // ImageDecoder applies the camera orientation.
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val scale = minOf(1f, 4096f / maxOf(info.size.width, info.size.height))
                decoder.setTargetSize((info.size.width * scale).toInt(), (info.size.height * scale).toInt())
            }
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            val options = BitmapFactory.Options().apply { inSampleSize = maxOf(1, maxOf(bounds.outWidth, bounds.outHeight) / 4096) }
            context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) } ?: unreadable()
        }
        return calendar(bitmap)
    }

    fun file(context: Context, uri: Uri): String {
        val resolver = context.contentResolver
        var name = uri.lastPathSegment ?: ""
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use {
            if (it.moveToFirst()) {
                name = it.getString(0) ?: name
                if (!it.isNull(1) && it.getLong(1) > 5_000_000) throw AppError("Choose a roster smaller than 5 MB.")
            }
        }
        if (name.lowercase().endsWith(".pdf") || resolver.getType(uri) == "application/pdf") {
            val descriptor = resolver.openFileDescriptor(uri, "r") ?: throw AppError("Choose a PDF with 1–12 pages.")
            descriptor.use {
                PdfRenderer(it).use { pdf ->
                    if (pdf.pageCount !in 1..12) throw AppError("Choose a PDF with 1–12 pages.")
                    val pages = (0 until pdf.pageCount).map { i ->
                        pdf.openPage(i).use { page ->
                            val bitmap = Bitmap.createBitmap(2400, 2400 * page.height / page.width, Bitmap.Config.ARGB_8888)
                            bitmap.eraseColor(Color.WHITE)
                            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            calendar(bitmap)
                        }
                    }
                    if (pages.map { p -> p.substringBefore('\n') }.toSet().size != 1)
                        throw AppError("Import one monthly roster at a time. Each PDF page must contain a complete monthly calendar.")
                    return pages.joinToString("\n")
                }
            }
        }
        val bytes = resolver.openInputStream(uri)?.use { it.readNBytesCompat(5_000_001) } ?: throw AppError("Use a UTF-8 calendar or text file.")
        if (bytes.size > 5_000_000) throw AppError("Choose a roster smaller than 5 MB.")
        val utf16 = bytes.size >= 2 && (bytes[0] == 0xFF.toByte() || bytes[0] == 0xFE.toByte())
        return String(bytes, if (utf16) Charsets.UTF_16 else Charsets.UTF_8)
    }

    private fun java.io.InputStream.readNBytesCompat(limit: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(65536)
        while (out.size() < limit) {
            val n = read(buffer)
            if (n < 0) break
            out.write(buffer, 0, n)
        }
        return out.toByteArray()
    }
}
