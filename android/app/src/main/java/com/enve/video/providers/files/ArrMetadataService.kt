package com.enve.video.providers.files

import com.enve.video.core.providers.MediaMetadataKind
import com.enve.video.core.providers.MediaMetadataMatch
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.HttpUrl.Companion.toHttpUrl

@Singleton
class ArrMetadataService @Inject constructor() {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .build()
    private val json = Json { ignoreUnknownKeys = true }

    suspend fun search(query: String, year: Int?): List<MediaMetadataMatch> = coroutineScope {
        val movies = async { runCatching { searchMovies(query, year) }.getOrDefault(emptyList()) }
        val series = async { runCatching { searchSeries(query) }.getOrDefault(emptyList()) }
        (movies.await() + series.await()).distinctBy { "${it.kind}:${it.id}" }.take(30)
    }

    private suspend fun searchMovies(query: String, year: Int?): List<MediaMetadataMatch> {
        val url = "https://api.radarr.video/v1/search".toHttpUrl().newBuilder()
            .addQueryParameter("q", query)
            .addQueryParameter("year", year?.toString().orEmpty())
            .build()
        return getArray(url.toString()).mapNotNull { item ->
            val id = item.int("TmdbId", "tmdbId") ?: return@mapNotNull null
            MediaMetadataMatch(
                id = "tmdb:$id",
                kind = MediaMetadataKind.MOVIE,
                title = item.string("Title", "title") ?: return@mapNotNull null,
                year = item.int("Year", "year"),
                summary = item.string("Overview", "overview"),
                posterUrl = item.image("Poster"),
                backdropUrl = item.image("Fanart"),
                genres = item.stringArray("Genres", "genres"),
                studio = null,
                audienceRating = item.rating(),
                source = "Radarr · TMDB",
            )
        }
    }

    private suspend fun searchSeries(query: String): List<MediaMetadataMatch> {
        val url = "https://skyhook.sonarr.tv/v1/tvdb/search/en/".toHttpUrl().newBuilder()
            .addQueryParameter("term", query)
            .build()
        return getArray(url.toString()).mapNotNull { item ->
            val id = item.int("tvdbId") ?: return@mapNotNull null
            MediaMetadataMatch(
                id = "tvdb:$id",
                kind = MediaMetadataKind.SERIES,
                title = item.string("title") ?: return@mapNotNull null,
                year = item.string("firstAired")?.take(4)?.toIntOrNull(),
                summary = item.string("overview"),
                posterUrl = item.image("Poster"),
                backdropUrl = item.image("Fanart"),
                genres = item.stringArray("genres"),
                studio = item.string("network", "originalNetwork"),
                audienceRating = item.obj("rating")?.string("value")?.toDoubleOrNull(),
                source = "Sonarr · TVDB",
            )
        }
    }

    private suspend fun getArray(url: String): List<JsonObject> = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(url)
            .header("User-Agent", "EnveVideo/1.0")
            .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) error("Metadata lookup failed (${response.code})")
            val root = json.parseToJsonElement(response.body?.string().orEmpty())
            root.jsonArray.map { it.jsonObject }
        }
    }

    private fun JsonObject.element(vararg keys: String): JsonElement? =
        keys.firstNotNullOfOrNull { this[it] }

    private fun JsonObject.string(vararg keys: String): String? =
        element(*keys)?.jsonPrimitive?.content?.takeIf { it.isNotBlank() }

    private fun JsonObject.int(vararg keys: String): Int? =
        element(*keys)?.jsonPrimitive?.intOrNull

    private fun JsonObject.obj(vararg keys: String): JsonObject? =
        element(*keys) as? JsonObject

    private fun JsonObject.stringArray(vararg keys: String): List<String> =
        (element(*keys) as? JsonArray)?.mapNotNull { it.jsonPrimitive.content.takeIf(String::isNotBlank) }.orEmpty()

    private fun JsonObject.image(type: String): String? {
        val images = element("Images", "images") as? JsonArray ?: return null
        return images.mapNotNull { it as? JsonObject }
            .firstOrNull { it.string("CoverType", "coverType").equals(type, ignoreCase = true) }
            ?.string("Url", "url")
    }

    private fun JsonObject.rating(): Double? {
        val ratings = element("Ratings", "ratings") as? JsonArray ?: return null
        return ratings.mapNotNull { it as? JsonObject }
            .firstOrNull { it.string("Origin", "origin").equals("Tmdb", ignoreCase = true) }
            ?.element("Value", "value")?.jsonPrimitive?.doubleOrNull
    }
}
