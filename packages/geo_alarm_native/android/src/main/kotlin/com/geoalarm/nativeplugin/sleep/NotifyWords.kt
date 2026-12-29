package com.geoalarm.nativeplugin.sleep

import java.text.Normalizer
import java.util.Locale

/**
 * Finds what somebody typed in what an app wrote. Forgiving on purpose: mails
 * and messages differ from what people type in capitals, accents, line breaks,
 * curly quotes, invisible characters and word order. Pure Kotlin: see
 * NotifyRuleTest.
 */
class NotifyText(raw: String) {
    private val plain = plain(raw)

    private class Word(val forms: List<String>)

    private val words: List<Word> by lazy {
        plain.split(' ').filter { it.isNotEmpty() }.map { w ->
            // "e-mail" is found by e-mail, email and mail; "5,000" by 5000.
            Word((listOf(w, w.replace(marks, "")) + w.split(marks)).filter { it.isNotEmpty() }.distinct())
        }
    }

    /**
     * One word: anywhere, also inside a longer one. Several: all of them,
     * close together, in any order ("server down" finds "the server is
     * down"). In "quotes": exactly these whole words.
     */
    fun has(typed: String): Boolean {
        val needle = plain(typed)
        if (needle.isEmpty()) return false
        unquote(needle)?.let { return hasExactly(it) }
        if (needle in plain) return true
        val wanted = needle.split(' ').map { w ->
            // "c++" must not shrink to a "c" that every other word starts with.
            w.replace(marks, "").let { if (it.length < 2) w else it }
        }
        if (wanted.size == 1) return words.any { it.startsLike(wanted[0]) }
        return near(wanted)
    }

    /** For words that keep an alarm silent: only the phrase as typed. */
    fun hasPhrase(typed: String): Boolean {
        val needle = plain(typed)
        if (needle.isEmpty()) return false
        return unquote(needle)?.let { hasExactly(it) } ?: (needle in plain)
    }

    /** For people who keep it silent: "Ana" must not silence "Anand". */
    fun hasName(typed: String): Boolean {
        val needle = plain(typed)
        return needle.isNotEmpty() && hasExactly(unquote(needle) ?: needle)
    }

    private fun hasExactly(phrase: String): Boolean {
        val spaced = phrase.replace(marks, " ").trim()
        if (spaced.isEmpty()) return phrase.isNotBlank() && phrase in plain
        return " ${spaced.replace(spaces, " ")} " in
            " ${plain.replace(marks, " ").replace(spaces, " ").trim()} "
    }

    private fun near(wanted: List<String>): Boolean {
        val reach = wanted.size + SLACK
        val lastAt = IntArray(wanted.size) { -1 }
        words.forEachIndexed { i, word ->
            wanted.forEachIndexed { k, w -> if (word.startsLike(w)) lastAt[k] = i }
            if (lastAt.all { it >= 0 && i - it < reach }) return true
        }
        return false
    }

    private fun Word.startsLike(w: String) = forms.any { it.startsWith(w) }

    companion object {
        /** Words that may stand between the ones looked for. */
        private const val SLACK = 8

        private val accents = Regex("[\\u0300-\\u036f]")
        // Zero-width and soft characters; mails use them to pad the preview.
        private val invisible = Regex("[\\p{Cf}\\ufe00-\\ufe0f]")
        private val spaces = Regex("\\s+")
        private val marks = Regex("[^\\p{L}\\p{M}\\p{N}]+")
        private val apostrophes = Regex("[\\u2018\\u2019\\u02bc\\u00b4`]")
        private val quotes = Regex("[\\u201c-\\u201f\\u00ab\\u00bb]")
        private val dashes = Regex("[\\u2010-\\u2015\\u2212]")

        fun plain(s: String): String =
            Normalizer.normalize(
                s.replace(apostrophes, "'").replace(quotes, "\"").replace(dashes, "-"),
                Normalizer.Form.NFKD,
            )
                .replace(accents, "")
                .replace(invisible, "")
                .lowercase(Locale.ROOT)
                .replace(spaces, " ")
                .trim()

        private fun unquote(s: String): String? =
            if (s.length > 2 && s.startsWith('"') && s.endsWith('"')) {
                s.substring(1, s.length - 1).trim().takeIf { it.isNotEmpty() }
            } else null
    }
}

/** One thing a notification says. [stamp] tells two equal ones apart. */
class NotifyPart(val text: String, val stamp: Long = 0)

/**
 * Apps post the same notification again and again: to refresh it, or to add a
 * message to the ones already there. Remembers hashes, in memory only, so that
 * just what is new is compared; an old message must not ring twice.
 */
class SeenParts(private val limit: Int = 200) {
    private val seen = object : LinkedHashMap<String, Set<Int>>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Set<Int>>) =
            size > limit
    }

    /** The parts of notification [key] that were not in it before. */
    fun fresh(key: String, parts: List<NotifyPart>): List<String> {
        val count = HashMap<String, Int>()
        val now = parts.map { p ->
            val nth = (count[p.text] ?: 0) + 1
            count[p.text] = nth
            p.text to listOf(p.text, p.stamp, nth).hashCode()
        }
        val before = seen.put(key, now.map { it.second }.toSet()).orEmpty()
        return now.filter { it.second !in before }.map { it.first }.distinct()
    }

    fun forget(key: String) {
        seen.remove(key)
    }
}
