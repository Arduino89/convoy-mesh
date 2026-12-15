package com.example.convoy_mesh

/** A session stays fenced until the radio and foreground lease both report release. */
internal class WifiDirectCleanup(
    val sessionId: String,
    private val release: ((Boolean) -> Unit) -> Unit,
    private val finished: () -> Unit,
) {
    private val replies = mutableListOf<(Boolean) -> Unit>()
    private var running = false

    fun run(reply: ((Boolean) -> Unit)? = null) {
        reply?.let { replies.add(it) }
        if (running) return
        running = true
        var resolved = false
        release callback@{ released ->
            if (resolved) return@callback
            resolved = true
            running = false
            val completed = replies.toList()
            replies.clear()
            if (released) finished()
            completed.forEach { it(released) }
        }
    }
}
