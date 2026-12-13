package com.control4free.data.webrtc

import org.webrtc.*

/**
 * Singleton WebRTC PeerConnectionFactory.
 * Initialized lazily on first use (main thread with Looper).
 * Uses minimal configuration for data channels only (no video).
 */
object WebRTCFactory {
    @Volatile private var instance: PeerConnectionFactory? = null
    private val lock = Any()

    fun get(): PeerConnectionFactory {
        return instance ?: synchronized(lock) {
            instance ?: PeerConnectionFactory.builder()
                // We only use data channels, no video - so no encoder/decoder factories needed
                .createPeerConnectionFactory()
                    .also { instance = it }
        }
    }

    fun release() {
        instance?.dispose()
        instance = null
    }
}