package com.cleanme.core.media

import android.os.Environment
import android.os.StatFs

/** Space on the phone. */
data class DeviceStorage(val total: Long, val free: Long) {
    val used: Long get() = total - free

    /** Less than a tenth, or than 5 GB, is left. */
    val isLow: Boolean get() = total > 0 && (free < 5_000_000_000 || free.toDouble() / total < 0.1)

    companion object {
        fun current(): DeviceStorage? = runCatching {
            StatFs(Environment.getDataDirectory().path).run { DeviceStorage(totalBytes, availableBytes) }
        }.getOrNull()
    }
}
