package com.control4free.data.webrtc

import android.content.Context
import org.webrtc.*

/**
 * Singleton WebRTC PeerConnectionFactory.
 * Must be initialized on a thread with a Looper (main thread).
 * Uses minimal configuration for data channels only (no video).
 */
object WebRTCFactory {
    @Volatile private var instance: PeerConnectionFactory? = null
    private val lock = Any()

    fun initialize(context: Context): PeerConnectionFactory {
        return instance ?: synchronized(lock) {
            instance ?: PeerConnectionFactory.builder(context)
                // We only use data channels, no video - so no encoder/decoder factories needed
                .createPeerConnectionFactory()
                    .also { instance = it }
        }
    }

    fun get(): PeerConnectionFactory? = instance

    fun release() {
        instance?.dispose()
        instance = null
    }
}