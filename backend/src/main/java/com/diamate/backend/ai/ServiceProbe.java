package com.diamate.backend.ai;

import java.time.Duration;

import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;

import com.diamate.backend.api.dto.response.SystemStatusResponse.ServiceStatus;

/**
 * Asks one of the Python services whether it is up (its health path), with short timeouts of its own so the admin's
 * status page never waits long for a stopped service. UP only for a 2xx answer in time; anything else is DOWN.
 */
public class ServiceProbe {

    private final String name;
    private final String path;
    private final RestClient client;

    public ServiceProbe(String name, String baseUrl, String path, Duration connectTimeout, Duration readTimeout) {
        this.name = name;
        this.path = path;
        SimpleClientHttpRequestFactory requestFactory = new SimpleClientHttpRequestFactory();
        requestFactory.setConnectTimeout(connectTimeout);
        requestFactory.setReadTimeout(readTimeout);
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(requestFactory).build();
    }

    public ServiceStatus check() {
        long start = System.nanoTime();
        try {
            client.get().uri(path).retrieve().toBodilessEntity(); // a 4xx or 5xx throws
            return ServiceStatus.up(name, Duration.ofNanos(System.nanoTime() - start).toMillis());
        } catch (RestClientException e) {
            return ServiceStatus.down(name); // refused, timed out or an error status
        }
    }
}
