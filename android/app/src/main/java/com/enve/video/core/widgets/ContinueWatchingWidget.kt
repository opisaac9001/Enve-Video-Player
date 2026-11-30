package com.enve.video.core.widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.drawable.toBitmap
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.action.actionStartActivity
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import coil.ImageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import com.enve.video.MainActivity
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

data class VideoWidgetTarget(val connectionId: String, val ratingKey: String, val title: String)

data class VideoWidgetItem(
    val connectionId: String,
    val ratingKey: String,
    val title: String,
    val subtitle: String,
    val progress: Float,
    val artworkUrl: String?,
)

internal data class StoredVideoWidgetItem(
    val connectionId: String,
    val ratingKey: String,
    val title: String,
    val subtitle: String,
    val progress: Float,
    val artworkPath: String?,
)

internal fun videoArtworkFingerprint(url: String): String =
    MessageDigest.getInstance("SHA-256").digest(url.toByteArray(Charsets.UTF_8))
        .joinToString("") { "%02x".format(it) }

internal object VideoWidgetStore {
    private const val PREFS = "enve_video_widget"

    @Synchronized
    fun save(context: Context, items: List<VideoWidgetItem>): Set<Int> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val fingerprints = items.map { it.artworkUrl?.let(::videoArtworkFingerprint) }
        val changedArtwork = items.indices.filterTo(mutableSetOf()) { index ->
            prefs.getString("artwork_fingerprint_$index", null) != fingerprints[index]
        }
        val artwork = items.indices.associateWith { index ->
            if (index in changedArtwork) null else prefs.getString("artwork_$index", null)
        }
        // Clear legacy signed URLs and entries beyond the current item count.
        prefs.edit().clear().putInt("count", items.size).apply {
            items.forEachIndexed { index, item ->
                putString("connection_$index", item.connectionId)
                putString("rating_$index", item.ratingKey)
                putString("title_$index", item.title)
                putString("subtitle_$index", item.subtitle)
                putFloat("progress_$index", item.progress)
                putString("artwork_fingerprint_$index", fingerprints[index])
                putString("artwork_$index", artwork[index])
            }
        }.apply()
        return changedArtwork
    }

    fun load(context: Context): List<StoredVideoWidgetItem> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        return (0 until prefs.getInt("count", 0).coerceAtMost(6)).mapNotNull { index ->
            val ratingKey = prefs.getString("rating_$index", null) ?: return@mapNotNull null
            StoredVideoWidgetItem(
                connectionId = prefs.getString("connection_$index", "").orEmpty(),
                ratingKey = ratingKey,
                title = prefs.getString("title_$index", "Continue Watching").orEmpty(),
                subtitle = prefs.getString("subtitle_$index", "Resume").orEmpty(),
                progress = prefs.getFloat("progress_$index", 0f),
                artworkPath = prefs.getString("artwork_$index", null),
            )
        }
    }

    @Synchronized
    fun saveArtwork(context: Context, index: Int, fingerprint: String, path: String): Boolean {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getString("artwork_fingerprint_$index", null) != fingerprint) return false
        prefs.edit().putString("artwork_$index", path).apply()
        return true
    }
}

@Singleton
class VideoWidgetPublisher @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun publish(items: List<VideoWidgetItem>) {
        val trimmed = items.take(6)
        val changedArtwork = VideoWidgetStore.save(context, trimmed)
        scope.launch { ContinueWatchingWidget().updateAll(context) }
        trimmed.forEachIndexed { index, item ->
            if (index !in changedArtwork) return@forEachIndexed
            val url = item.artworkUrl ?: return@forEachIndexed
            scope.launch { cacheArtwork(index, url) }
        }
    }

    private suspend fun cacheArtwork(index: Int, url: String) {
        val fingerprint = videoArtworkFingerprint(url)
        val result = ImageLoader(context).execute(
            ImageRequest.Builder(context).data(url).diskCacheKey(fingerprint).memoryCacheKey(fingerprint)
                .size(720, 405).allowHardware(false).build(),
        ) as? SuccessResult ?: return
        val file = File(context.filesDir, "widget_video_$fingerprint.jpg")
        FileOutputStream(file).use { output ->
            result.drawable.toBitmap(720, 405).compress(Bitmap.CompressFormat.JPEG, 84, output)
        }
        if (VideoWidgetStore.saveArtwork(context, index, fingerprint, file.absolutePath)) {
            ContinueWatchingWidget().updateAll(context)
        }
    }
}

private val ink = ColorProvider(Color(0xFF151210))
private val elevated = ColorProvider(Color(0xFF2A2420))
private val text = ColorProvider(Color(0xFFF2EBDD))
private val secondary = ColorProvider(Color(0xFFB7AA9B))
private val ember = ColorProvider(Color(0xFFF5921A))

class ContinueWatchingWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(
        setOf(DpSize(120.dp, 120.dp), DpSize(250.dp, 120.dp), DpSize(250.dp, 250.dp)),
    )

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val items = VideoWidgetStore.load(context)
        provideContent {
            val size = LocalSize.current
            when {
                items.isEmpty() -> EmptyWidget()
                size.width < 180.dp -> CompactWidget(items.first())
                size.height < 180.dp -> WideWidget(items)
                else -> LargeWidget(items)
            }
        }
    }

    @Composable
    private fun CompactWidget(item: StoredVideoWidgetItem) {
        Box(
            GlanceModifier.fillMaxSize().background(ink).cornerRadius(24.dp)
                .clickable(resumeAction(item)),
        ) {
            Artwork(item, GlanceModifier.fillMaxSize())
            Column(GlanceModifier.fillMaxSize().padding(12.dp)) {
                Spacer(GlanceModifier.height(66.dp))
                Text(item.title, style = TextStyle(text, 14.sp, FontWeight.Bold), maxLines = 2)
                Text(item.subtitle, style = TextStyle(secondary, 11.sp), maxLines = 1)
                Spacer(GlanceModifier.height(6.dp))
                Progress(item.progress, 90.dp)
            }
        }
    }

    @Composable
    private fun WideWidget(items: List<StoredVideoWidgetItem>) {
        val lead = items.first()
        Row(GlanceModifier.fillMaxSize().background(ink).cornerRadius(24.dp).padding(14.dp)) {
            Column(GlanceModifier.width(150.dp).clickable(resumeAction(lead))) {
                Artwork(lead, GlanceModifier.fillMaxWidth().height(78.dp).cornerRadius(14.dp))
                Spacer(GlanceModifier.height(6.dp))
                Text(lead.title, style = TextStyle(text, 14.sp, FontWeight.Bold), maxLines = 1)
                Progress(lead.progress, 140.dp)
            }
            Spacer(GlanceModifier.width(14.dp))
            Column {
                Text("CONTINUE WATCHING", style = TextStyle(ember, 10.sp, FontWeight.Bold))
                items.drop(1).take(2).forEach { item ->
                    Spacer(GlanceModifier.height(10.dp))
                    Text(item.title, style = TextStyle(text, 12.sp, FontWeight.Bold), maxLines = 1, modifier = GlanceModifier.clickable(resumeAction(item)))
                    Progress(item.progress, 104.dp)
                }
            }
        }
    }

    @Composable
    private fun LargeWidget(items: List<StoredVideoWidgetItem>) {
        val lead = items.first()
        Column(GlanceModifier.fillMaxSize().background(ink).cornerRadius(24.dp).padding(16.dp)) {
            Artwork(lead, GlanceModifier.fillMaxWidth().height(130.dp).cornerRadius(18.dp).clickable(resumeAction(lead)))
            Spacer(GlanceModifier.height(10.dp))
            Text(lead.title, style = TextStyle(text, 17.sp, FontWeight.Bold), maxLines = 1)
            Text(lead.subtitle, style = TextStyle(secondary, 11.sp), maxLines = 1)
            Spacer(GlanceModifier.height(6.dp))
            Progress(lead.progress, 218.dp)
            items.drop(1).take(2).forEach { item ->
                Spacer(GlanceModifier.height(10.dp))
                Text(item.title, style = TextStyle(text, 12.sp, FontWeight.Bold), maxLines = 1, modifier = GlanceModifier.clickable(resumeAction(item)))
            }
        }
    }

    @Composable
    private fun Artwork(item: StoredVideoWidgetItem, modifier: GlanceModifier) {
        val bitmap = item.artworkPath?.let(BitmapFactory::decodeFile)
        if (bitmap != null) {
            Image(ImageProvider(bitmap), null, modifier, ContentScale.Crop)
        } else {
            Box(modifier.background(elevated)) {}
        }
    }

    @Composable
    private fun Progress(value: Float, width: Dp) {
        Box(GlanceModifier.width(width).height(4.dp).cornerRadius(2.dp).background(elevated)) {
            Box(GlanceModifier.width(width * value.coerceIn(0f, 1f)).height(4.dp).cornerRadius(2.dp).background(ember)) {}
        }
    }

    @Composable
    private fun EmptyWidget() {
        Column(GlanceModifier.fillMaxSize().background(ink).cornerRadius(24.dp).padding(16.dp)) {
            Text("ENVE VIDEO", style = TextStyle(ember, 10.sp, FontWeight.Bold))
            Spacer(GlanceModifier.height(10.dp))
            Text("Nothing to resume", style = TextStyle(text, 15.sp, FontWeight.Bold))
            Text("Watch something in Enve first.", style = TextStyle(secondary, 11.sp), maxLines = 2)
        }
    }

    private fun resumeAction(item: StoredVideoWidgetItem) = actionStartActivity<MainActivity>(
        actionParametersOf(
            ActionParameters.Key<String>(MainActivity.EXTRA_CONNECTION_ID) to item.connectionId,
            ActionParameters.Key<String>(MainActivity.EXTRA_RATING_KEY) to item.ratingKey,
            ActionParameters.Key<String>(MainActivity.EXTRA_TITLE) to item.title,
        ),
    )
}

class ContinueWatchingWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = ContinueWatchingWidget()
}
