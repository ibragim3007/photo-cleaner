package com.cleanme.core.data.swipe

import com.cleanme.core.common.AppTime
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.premium.PremiumStatus
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Free compressions: one more arrives every day, up to seven saved. One compression is one photo or
 * video replaced by its lighter copy; a batch bigger than what's saved is Premium's.
 *
 * Gifts add on top and may go past the cap; daily ones stop at it. Spent only for files that really
 * got lighter.
 */
@Singleton
class CompressCredits @Inject constructor(
    private val store: KeyValueStore,
    private val premium: PremiumStatus,
    private val time: AppTime,
    flags: LaunchFlags,
) {
    private val state = MutableStateFlow(store.int(BALANCE) ?: PER_DAY)
    val balance: StateFlow<Int> = state.asStateFlow()
    val isPremium: Boolean get() = premium.isPremium

    init {
        if (!store.contains(ACCRUAL)) store.put(ACCRUAL, time.today().toEpochDay())
        refresh()
        flags.int("compressCredits")?.let { save(it.coerceIn(0, CAP)) }
    }

    fun allows(count: Int): Boolean = isPremium || count <= balance.value

    /** When the next free compression arrives. */
    val nextAt: Instant get() = time.startOf(time.today().plusDays(1))

    /** Adds a compression for every day since the last one, up to the cap. */
    fun refresh() {
        val today = time.today().toEpochDay()
        val days = (today - (store.long(ACCRUAL) ?: today)).toInt()
        // Daily ones stop at the cap, but never take away what a gift put over it.
        if (days > 0) save(max(balance.value, min(CAP, balance.value + days * PER_DAY)))
        store.put(ACCRUAL, today)
    }

    fun addGift(count: Int) {
        refresh()
        save(balance.value + count)
    }

    /** [count] files were compressed. Premium spends nothing. */
    fun spend(count: Int) {
        if (isPremium || count <= 0) return
        refresh()
        save(max(0, balance.value - count))
    }

    fun reset() {
        store.put(ACCRUAL, time.today().toEpochDay())
        save(PER_DAY)
    }

    private fun save(value: Int) {
        state.value = value
        store.put(BALANCE, value)
    }

    companion object {
        const val PER_DAY = 1
        const val CAP = 7
        private const val BALANCE = "compressCredits.balance"
        private const val ACCRUAL = "compressCredits.lastAccrualDay"
    }
}

/**
 * The prize at the end of the swipe bar: swiping through today's free portion earns [SIZE]
 * compressions, opened after the next cleanup. One a day; earned and not opened by midnight, it's
 * gone. Premium compresses without limits, so it never gets one.
 */
@Singleton
class CompressGift @Inject constructor(
    private val store: KeyValueStore,
    private val premium: PremiumStatus,
    private val credits: CompressCredits,
    private val time: AppTime,
    flags: LaunchFlags,
) {
    private val ready = MutableStateFlow(false)

    /** Earned today and still closed. */
    val isReady: StateFlow<Boolean> = ready.asStateFlow()

    init {
        if ("compressGiftReady" in flags) {
            store.put(EARNED, today)
            store.remove(OPENED)
        }
        refresh()
    }

    /** Shown on the bar at all: free users only. */
    val isOffered: Boolean get() = !premium.isPremium
    val isOpenedToday: Boolean get() = store.long(OPENED) == today

    fun refresh() {
        ready.value = isOffered && store.long(EARNED) == today && !isOpenedToday
    }

    /** Today's portion is swiped through. Safe to call again. */
    fun earn() {
        if (isOffered) store.put(EARNED, today)
        refresh()
    }

    /** Opens the gift: the compressions go onto the balance. Returns whether there was one. */
    fun open(): Boolean {
        refresh()
        if (!isReady.value) return false
        store.put(OPENED, today)
        credits.addGift(SIZE)
        refresh()
        return true
    }

    private val today: Long get() = time.today().toEpochDay()

    companion object {
        const val SIZE = 3
        private const val EARNED = "compressGift.earnedDay"
        private const val OPENED = "compressGift.openedDay"
    }
}
