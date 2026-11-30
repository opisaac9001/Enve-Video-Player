package com.enve.video.core.integration

import android.net.Uri

// Keep enve-notes://capture query parameters compatible with Enve Notes and the iOS client.
object EnveNotesCaptureLink {
    fun url(displayTitle: String, ratingKey: String, timestampMillis: Long): Uri =
        Uri.Builder()
            .scheme("enve-notes")
            .authority("capture")
            .appendQueryParameter("title", "$displayTitle — Scene note")
            .appendQueryParameter("tags", "video,scene")
            .appendQueryParameter("app", "video")
            .appendQueryParameter("type", "scene")
            .appendQueryParameter("provider", "Enve Video")
            .appendQueryParameter("externalID", ratingKey)
            .appendQueryParameter("sourceTitle", displayTitle)
            .appendQueryParameter("timestamp", (timestampMillis / 1000.0).toString())
            .build()
}
