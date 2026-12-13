package com.control4free.data.webrtc;

import okhttp3.MediaType;

/**
 * Java helper to create MediaType without Kotlin deprecation issues.
 * Java doesn't treat MediaType.parse() as deprecated error.
 */
public final class MediaTypeHelper {
    private MediaTypeHelper() {
        // Utility class
    }

    public static MediaType createSdpMediaType() {
        return MediaType.parse("application/sdp");
    }
}