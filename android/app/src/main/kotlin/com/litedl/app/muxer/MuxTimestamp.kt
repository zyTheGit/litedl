package com.litedl.app.muxer

/** MediaMuxer requires strictly increasing presentation timestamps within each track. */
internal object MuxTimestamp {
    fun next(lastUs: Long, proposedUs: Long): Long =
        if (proposedUs > lastUs) proposedUs else lastUs + 1L
}
