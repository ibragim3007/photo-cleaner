package com.cleanme.core.media

import android.content.IntentSender
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import javax.inject.Inject
import javax.inject.Singleton

/**
 * The system's own confirmations (move to trash, write access). Android only shows them for an
 * activity, while the ones who need the answer are ViewModels: they suspend in [confirm], and the
 * activity on screen shows the prompts from [requests].
 */
@Singleton
class SystemPrompts @Inject constructor() {
    class Request internal constructor(val sender: IntentSender) {
        internal val answer = CompletableDeferred<Boolean>()
        fun answer(isConfirmed: Boolean) {
            answer.complete(isConfirmed)
        }
    }

    private val channel = Channel<Request>(Channel.UNLIMITED)
    private val turn = Mutex()

    /** Collected by the activity while it's on screen. */
    val requests: Flow<Request> = channel.receiveAsFlow()

    /** Shows the prompt; `true` once the user agreed. One at a time. */
    suspend fun confirm(sender: IntentSender): Boolean = turn.withLock {
        val request = Request(sender)
        channel.send(request)
        request.answer.await()
    }
}
