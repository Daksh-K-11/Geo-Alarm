package com.geoalarm.nativeplugin.sleep

/** What a notification has to do with a call or an online meeting. */
enum class CallKind {
    /** Certainly a message, whatever it says. */
    MESSAGE,

    /** Nothing about it says call. */
    OTHER,

    /** Ringing, or going on. */
    LIVE,
    MISSED,
}

/**
 * Tells calls from messages. Most apps mark their calls for Android; the
 * channel and a few fixed phrases catch those that do not. Pure Kotlin: see
 * NotifyCallsTest.
 */
object CallSigns {
    private const val CALL = "call"
    private const val MISSED_CALL = "missed_call"
    private val messages = setOf("msg", "email", "event", "reminder", "alarm", "social")

    private val camel = Regex("(?<=[a-z])(?=[A-Z])")
    private val notLetters = Regex("[^A-Za-z]+")
    private val callWords = setOf("call", "calls", "calling", "voip", "incall", "huddle", "huddles")

    private const val KIND = "(?:(?:group|voice|video|audio|phone|whatsapp|teams) )*"
    private val missed = Regex("(?:\\d+ )?missed ${KIND}calls?(?: from .+)?")
    private val live = listOf(
        Regex("(?:incoming|outgoing|ongoing|active|current) $KIND(?:call|meeting)(?: from .+)?"),
        Regex("$KIND(?:call|meeting) (?:in progress|started|ended)"),
        Regex("(?:.+ (?:is|are) )?calling(?: you)?(?: from .+)?"),
        Regex("ringing"),
        Regex("(?:tap|click|touch) to (?:return to|join|open) (?:the |your )?$KIND(?:call|meeting)"),
        Regex(".+ (?:joined|left|started|ended|is in) (?:the |a |your )?$KIND(?:call|meeting)"),
    )

    /**
     * [chat]: carries chat messages. [callStyle]: drawn by Android as a call.
     * [fullScreen]: wants to cover the screen. [lines]: what it says.
     */
    fun kind(
        category: String?,
        channel: String?,
        chat: Boolean,
        callStyle: Boolean,
        fullScreen: Boolean,
        ongoing: Boolean,
        lines: List<String>,
    ): CallKind {
        if (category == MISSED_CALL) return CallKind.MISSED
        // Somebody may well write "missed call" in a message.
        val said = if (chat || category in messages) emptyList() else lines.map(::tidy)
        val isMissed = said.any(missed::matches)
        if (category == CALL || callStyle) return if (isMissed) CallKind.MISSED else CallKind.LIVE
        if (chat || category in messages) return CallKind.MESSAGE
        if (isMissed) return CallKind.MISSED
        val names = channel.orEmpty().replace(camel, " ").split(notLetters).map { it.lowercase() }
        return when {
            names.any { it in callWords } -> if ("missed" in names) CallKind.MISSED else CallKind.LIVE
            fullScreen && ongoing && category == null -> CallKind.LIVE
            said.any { s -> live.any { it.matches(s) } } -> CallKind.LIVE
            else -> CallKind.OTHER
        }
    }

    private fun tidy(s: String) =
        NotifyText.plain(s.take(120)).trim { !it.isLetterOrDigit() }
}

/**
 * Keeps the many notifications of one call together: it rings, is answered,
 * people join and leave, it ends, "missed call". In memory only.
 */
class CallWatch {
    private class Call(val old: Boolean) {
        val keys = mutableSetOf<String>()
        val rang = mutableSetOf<String>()
        var last = 0L
    }

    private val calls = HashMap<String, Call>()

    /**
     * Whether notification [key] of [app] belongs to a call. [showing]: all
     * the app shows now, or null if unknown. [old]: it was there before.
     */
    fun note(
        app: String,
        key: String,
        kind: CallKind,
        now: Long,
        showing: Set<String>?,
        old: Boolean = false,
    ): Boolean {
        val known = calls[app]
        // A call stays one when it is refreshed with other words.
        val isCall = kind == CallKind.LIVE || kind == CallKind.MISSED ||
            (kind == CallKind.OTHER && known != null && key in known.keys)
        if (!isCall) return false
        val same = known != null && run {
            if (showing != null) known.keys.retainAll(showing + key)
            known.keys.isNotEmpty() || now - known.last in 0 until PAUSE_MS
        }
        val call = if (same) known!! else Call(old).also { calls[app] = it }
        // "Missed call" stays in the bar long after the call.
        if (kind == CallKind.MISSED) call.keys -= key else call.keys += key
        call.last = now
        return true
    }

    /** True once for each alarm and call. */
    fun mayRing(app: String, alarmId: String): Boolean {
        val call = calls[app] ?: return true
        return call.rang.add(alarmId) && !call.old
    }

    fun ended(app: String, key: String, now: Long) {
        val call = calls[app] ?: return
        if (call.keys.remove(key)) call.last = now
    }

    private companion object {
        /** Between "ringing" and "in a call" there may be nothing to see. */
        const val PAUSE_MS = 10_000L
    }
}
