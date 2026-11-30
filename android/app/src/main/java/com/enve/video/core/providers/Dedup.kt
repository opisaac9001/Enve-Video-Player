package com.enve.video.core.providers

import com.enve.video.core.model.ServerConnection
import com.enve.video.providers.plex.PlexHubItem

// Collapses the same title across multiple sources into one card — same
// normalization rules as iOS DedupKey. Single-provider setups are unaffected.
object DedupKey {
    fun make(title: String, year: Int?): String {
        val folded = java.text.Normalizer.normalize(title, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{Mn}+"), "")
            .replace("&", "and")
            .lowercase()
        val stripped = folded.filter { it.isLetterOrDigit() || it == ' ' }
        var words = stripped.split(" ").filter { it.isNotEmpty() }
        if (words.firstOrNull() in listOf("the", "a", "an")) words = words.drop(1)
        val core = words.joinToString(" ")
        return if (year != null) "$core|$year" else core
    }

    fun forItem(item: PlexHubItem): String = when (item) {
        is PlexHubItem.Movie -> "movie|" + make(item.movie.title, item.movie.year)
        is PlexHubItem.Show -> "show|" + make(item.show.title, item.show.year)
        is PlexHubItem.Episode -> {
            val show = make(item.episode.grandparentTitle ?: item.episode.title, null)
            val s = item.episode.parentIndex?.toString() ?: "?"
            val e = item.episode.index?.toString() ?: "?"
            "ep|$show|s${s}e$e"
        }
    }
}

data class DedupedHubItem(
    val id: String,
    val primary: PlexHubItem,
    val sources: List<PlexHubItem>,
)

fun dedupeHubItems(items: List<PlexHubItem>): List<DedupedHubItem> {
    val buckets = LinkedHashMap<String, MutableList<PlexHubItem>>()
    for (item in items) {
        buckets.getOrPut(DedupKey.forItem(item)) { mutableListOf() }.add(item)
    }
    return buckets.map { (key, group) ->
        val primary = group.maxByOrNull { richness(it) } ?: group.first()
        DedupedHubItem(id = key, primary = primary, sources = group)
    }
}

// One copy of a title on one source — a row in the "Play from" picker.
data class HubItemSource(val item: PlexHubItem, val connectionId: String, val label: String)

fun List<ServerConnection>.sourceLabel(connectionId: String): String =
    firstOrNull { it.id == connectionId }?.let { "${it.name} · ${it.type.displayName}" } ?: "Source"

// Item id → every distinct copy of that title, for titles with more than one.
// Keyed by every copy's id so whichever copy won the dedupe (or a filtered
// re-dedupe) resolves to the same picker.
fun hubItemSources(entries: List<HubItemSource>): Map<String, List<HubItemSource>> {
    val result = mutableMapOf<String, List<HubItemSource>>()
    for (group in entries.groupBy { DedupKey.forItem(it.item) }.values) {
        val copies = group.distinctBy { it.connectionId to it.item.ratingKey }
        if (copies.size > 1) copies.forEach { result[it.item.id] = copies }
    }
    return result
}

fun PlexHubItem.withSourceIdentity(connectionId: String): PlexHubItem = when (this) {
    is PlexHubItem.Movie -> copy(movie = movie.copy(id = "$connectionId:${movie.id}"))
    is PlexHubItem.Show -> copy(show = show.copy(id = "$connectionId:${show.id}"))
    is PlexHubItem.Episode -> copy(episode = episode.copy(id = "$connectionId:${episode.id}"))
}

private fun richness(item: PlexHubItem): Int {
    var score = 0
    if (item.progressFraction != null) score += 4
    if (item.wideArtKey != null) score += 2
    if (item.thumbnailKey != null) score += 1
    return score
}
