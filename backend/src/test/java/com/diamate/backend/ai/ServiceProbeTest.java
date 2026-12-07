package com.diamate.backend.ai;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.time.Duration;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import com.diamate.backend.api.dto.response.SystemStatusResponse.ServiceStatus;
import com.sun.net.httpserver.HttpServer;

/** The health probe against a real local HTTP server: UP only for a 2xx in time, DOWN for everything else. */
class ServiceProbeTest {

    private HttpServer server;

    @AfterEach
    void stop() {
        if (server != null) {
            server.stop(0);
        }
    }

    @Test
    void a200IsUpWithItsResponseTime() throws IOException {
        String base = serve(200, 0);

        ServiceStatus status = probe(base, Duration.ofSeconds(2)).check();

        assertThat(status.name()).isEqualTo("ai-service");
        assertThat(status.status()).isEqualTo("UP");
        assertThat(status.responseTimeMs()).isNotNull().isGreaterThanOrEqualTo(0);
    }

    @Test
    void anErrorStatusIsDown() throws IOException {
        ServiceStatus status = probe(serve(503, 0), Duration.ofSeconds(2)).check();

        assertThat(status.status()).isEqualTo("DOWN");
        assertThat(status.responseTimeMs()).isNull();
    }

    @Test
    void nothingListeningIsDown() {
        // Port 9 (discard): nothing listens there, the connection is refused at once.
        assertThat(probe("http://127.0.0.1:9", Duration.ofSeconds(2)).check().status()).isEqualTo("DOWN");
    }

    @Test
    void anAnswerSlowerThanTheReadTimeoutIsDown() throws IOException {
        String base = serve(200, 1500);

        assertThat(probe(base, Duration.ofMillis(300)).check().status()).isEqualTo("DOWN");
    }

    private static ServiceProbe probe(String baseUrl, Duration readTimeout) {
        return new ServiceProbe("ai-service", baseUrl, "/health", Duration.ofSeconds(1), readTimeout);
    }

    /** A server on a free port that answers /health with this status after this delay. Returns its base URL. */
    private String serve(int status, long delayMillis) throws IOException {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/health", exchange -> {
            try {
                Thread.sleep(delayMillis);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
            byte[] body = "{\"status\":\"healthy\"}".getBytes();
            exchange.sendResponseHeaders(status, body.length);
            exchange.getResponseBody().write(body);
            exchange.close();
        });
        server.start();
        return "http://127.0.0.1:" + server.getAddress().getPort();
    }
}
