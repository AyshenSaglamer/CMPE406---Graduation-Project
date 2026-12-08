package com.diamate.backend.ai;

import java.net.SocketException;
import java.net.SocketTimeoutException;

/**
 * Whether a RestClientException that is not a ResourceAccessException was still caused by the network: the service
 * accepted the connection but then did not answer in time, or the connection broke while the answer was read. Spring
 * reports a read timeout that happens while it reads the response headers (to choose a message converter) as a plain
 * RestClientException ("Error while extracting response"), not as a ResourceAccessException. Without this check a
 * hung AI or food-vision service was answered with 502 "invalid response" instead of 503 "unavailable" (final
 * checklist, 25 November).
 */
final class NetworkFailure {

    private NetworkFailure() {
    }

    static boolean causedBy(Throwable error) {
        for (Throwable cause = error; cause != null; cause = cause.getCause()) {
            if (cause instanceof SocketTimeoutException || cause instanceof SocketException) {
                return true;
            }
            if (cause.getCause() == cause) {
                break;
            }
        }
        return false;
    }
}
