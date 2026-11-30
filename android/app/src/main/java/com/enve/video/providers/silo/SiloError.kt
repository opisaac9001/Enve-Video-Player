package com.enve.video.providers.silo

sealed class SiloError(message: String, cause: Throwable? = null) : Exception(message, cause) {
    object InvalidUrl : SiloError("Invalid Silo server URL.")
    object NotAuthenticated : SiloError("Not signed in to Silo.")
    object SessionExpired : SiloError("Your Silo sign-in expired. Sign in again in Settings → Sources & Servers.")
    object MissingProfile : SiloError("No Silo profile is available for this account.")
    object InvalidPin : SiloError("Incorrect profile PIN.")
    class PinLocked(retryAfterSeconds: Int?) : SiloError(
        "Too many incorrect PINs. Try again in ${((retryAfterSeconds ?: 300) + 59) / 60} minutes.",
    )
    object ProfileUnverified : SiloError("This profile requires PIN verification. Re-select the profile in Settings → Sources & Servers.")
    object PasswordChangeRequired : SiloError("This Silo account must change its password. Sign in on the Silo web app first, then try again.")
    object NoPlayableVersion : SiloError("This item does not have a playable file version.")
    object DownloadNotAllowed : SiloError("Downloads are not enabled for this Silo account.")
    object UnsupportedSort : SiloError("Silo can't sort by unplayed count.")
    object NoNativeSignInProvider : SiloError("This Silo server has no single sign-on provider available to apps.")
    object OAuthStateMismatch : SiloError("This sign-in didn't match the one Enve started. Nothing was signed in.")
    object OAuthWrongServer : SiloError("This sign-in came back from a different server. Nothing was signed in.")
    object OAuthTimedOut : SiloError("Single sign-on wasn't completed in time.")
    class OAuthFailed(val reason: String) : SiloError(
        when (reason) {
            "not_permitted" -> "The sign-in provider didn't allow this account."
            "account_required" -> "There's no Silo account for this sign-in, and the server doesn't create one."
            "email_in_use" -> "That email address already belongs to another Silo account."
            "account_disabled" -> "This account is disabled at the sign-in provider."
            "provider_unavailable" -> "The sign-in provider is unavailable. Try again later."
            "session_expired", "state_invalid" -> "The sign-in expired before it finished. Try again."
            else -> "Single sign-on failed."
        },
    )
    class PlaybackTerminal(val reason: String, detail: String, val retryable: Boolean) : SiloError(detail.ifBlank { "Silo can't play this on this device ($reason)." })
    object PlaybackSessionEnded : SiloError("The server ended this playback session.")
    class DependencyUnavailable(val retryAfterSeconds: Int?) : SiloError("The Silo server is temporarily unavailable. Try again shortly.")
    // RFC 9457 problem; `id` is the final segment of the problem type URI.
    class Problem(val status: Int, val id: String, val title: String, val detail: String, val retryAfterSeconds: Int?) :
        SiloError(detail.ifBlank { title.ifBlank { "Silo server error (HTTP $status)." } })
    class HttpError(val code: Int) : SiloError("Silo server error (HTTP $code).")
    class DecodingError(cause: Throwable) : SiloError("Unexpected response from Silo.", cause)
}
