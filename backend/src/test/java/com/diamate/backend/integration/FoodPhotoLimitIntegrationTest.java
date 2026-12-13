package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import javax.imageio.ImageIO;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

import com.diamate.backend.ai.FastApiFoodResult;
import com.diamate.backend.ai.FoodVisionClient;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.FoodVisionException;
import com.diamate.backend.exception.TooManyRequestsException;
import com.diamate.backend.service.FoodRecognitionService;

/** Five meal photos per user and day (V18), with the real counter SQL; only the photo model is a mock. */
class FoodPhotoLimitIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private FoodRecognitionService food;

    @Autowired
    private JdbcTemplate jdbc;

    @MockitoBean
    private FoodVisionClient model;

    @BeforeEach
    void theModelAnswers() {
        when(model.predict(any(), any(), any())).thenReturn(new FastApiFoodResult(true, "ResNet50",
                List.of(new FastApiFoodResult.Prediction("pizza", 0.9))));
    }

    @Test
    void theFifthPhotoIsAnsweredAndTheSixthIsRefusedBeforeTheModel() {
        long patient = register("Pia", Role.PATIENT);

        useAll(patient);

        assertThatThrownBy(() -> send(patient)).isInstanceOf(TooManyRequestsException.class);
        verify(model, times(5)).predict(any(), any(), any());
        assertThat(used(patient)).isEqualTo(5);
    }

    @Test
    void eachUserHasTheirOwnFive() {
        long patient = register("Pia", Role.PATIENT);
        long caregiver = register("Cem", Role.CAREGIVER);
        useAll(patient);

        useAll(caregiver);

        assertThat(used(caregiver)).isEqualTo(5);
    }

    @Test
    void theNextDayStartsAtZero() {
        long patient = register("Pia", Role.PATIENT);
        useAll(patient);
        jdbc.update("UPDATE food_photo_usage SET usage_date = usage_date - 1 WHERE user_id = ?", patient);

        send(patient);

        assertThat(used(patient)).isEqualTo(1);
    }

    @Test
    void aPhotoTheServiceCouldNotAnswerDoesNotCount() {
        long patient = register("Pia", Role.PATIENT);
        when(model.predict(any(), any(), any())).thenThrow(FoodVisionException.unavailable(null));

        for (int i = 0; i < 7; i++) {
            assertThatThrownBy(() -> send(patient)).isInstanceOf(FoodVisionException.class);
        }

        assertThat(used(patient)).isZero();
    }

    @Test
    void parallelPhotosCannotPassTheLimit() throws Exception {
        long patient = register("Pia", Role.PATIENT);
        Callable<String> call = () -> {
            try {
                send(patient);
                return "answered";
            } catch (TooManyRequestsException limited) {
                return "limited";
            }
        };
        List<String> results = new ArrayList<>();
        ExecutorService pool = Executors.newFixedThreadPool(15);
        try {
            for (Future<String> result : pool.invokeAll(Collections.nCopies(15, call))) {
                results.add(result.get());
            }
        } finally {
            pool.shutdown();
        }

        assertThat(results).filteredOn("answered"::equals).hasSize(5);
        assertThat(results).filteredOn("limited"::equals).hasSize(10);
    }

    @Test
    void deletingTheUserDeletesTheirCounter() {
        long patient = register("Pia", Role.PATIENT);
        send(patient);

        jdbc.update("DELETE FROM users WHERE id = ?", patient);

        assertThat(jdbc.queryForObject("SELECT count(*) FROM food_photo_usage WHERE user_id = ?", Integer.class,
                patient)).isZero();
    }

    private void useAll(long user) {
        for (int i = 0; i < 5; i++) {
            send(user);
        }
    }

    private void send(long user) {
        assertThat(food.recognize(user, new MockMultipartFile("image", "meal.png", "image/png", photo())).predictions())
                .isNotEmpty();
    }

    private static byte[] photo() {
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            ImageIO.write(new BufferedImage(32, 24, BufferedImage.TYPE_INT_RGB), "png", out);
            return out.toByteArray();
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    private int used(long user) {
        return jdbc.queryForObject("SELECT photo_count FROM food_photo_usage WHERE user_id = ?", Integer.class, user);
    }
}
