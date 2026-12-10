package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;

import com.diamate.backend.api.dto.request.AiFeedbackRequest;
import com.diamate.backend.api.dto.request.MealEntrySource;
import com.diamate.backend.api.dto.request.MealLogRequest;
import com.diamate.backend.entity.MealType;
import com.diamate.backend.entity.Role;
import com.diamate.backend.service.MealLogService;

/** The food photo feedback table (V17) with the real database, and its rows written with a photo meal. */
class AiFeedbackSchemaIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private MealLogService mealLogService;

    private long meal(long patient) {
        return jdbc.queryForObject("INSERT INTO meal_logs (patient_id, meal_type, eaten_at, source, ai_confidence) "
                + "VALUES (?, 'LUNCH', now(), 'AI_PHOTO', 0.42) RETURNING id", Long.class, patient);
    }

    private long feedback(long user, Long mealLog, String predicted, String confidence, String level,
            String corrected) {
        return jdbc.queryForObject("INSERT INTO ai_feedback (user_id, meal_log_id, predicted_food, confidence, "
                + "confidence_level, is_food, food_score, corrected_food, model_version) "
                + "VALUES (?, ?, ?, " + confidence + ", ?, true, 0.97, ?, 'resnet50-3bc8900d') RETURNING id",
                Long.class, user, mealLog, predicted, level, corrected);
    }

    private MealLogRequest photoMeal(UUID clientUuid, List<AiFeedbackRequest> feedback) {
        return new MealLogRequest(MealType.DINNER, Instant.now().minus(1, ChronoUnit.HOURS), "Lahmacun, Ayran",
                new BigDecimal("60"), null, null, null, null, MealEntrySource.AI_PHOTO, new BigDecimal("0.412"),
                clientUuid, feedback);
    }

    @Test
    void aPhotoMealSavesItsFeedbackOnceWithWasCorrectWorkedOutByTheDatabase() {
        long p = register("Fia", Role.PATIENT);
        UUID clientUuid = UUID.randomUUID();
        MealLogRequest request = photoMeal(clientUuid, List.of(
                new AiFeedbackRequest("pizza", 0.4123, "LOW", true, 0.97, "lahmacun", "resnet50-3bc8900d"),
                new AiFeedbackRequest("ayran", 0.91, "HIGH", true, 0.97, "ayran", "resnet50-3bc8900d")));

        long mealId = mealLogService.create(p, p, request).log().id();
        mealLogService.create(p, p, request); // resent after a network error: nothing new

        List<Map<String, Object>> rows = jdbc.queryForList("SELECT user_id, predicted_food, corrected_food, "
                + "was_correct, confidence_level FROM ai_feedback WHERE meal_log_id = ? ORDER BY id", mealId);
        assertThat(rows).hasSize(2);
        assertThat(rows.get(0)).containsEntry("user_id", p).containsEntry("corrected_food", "lahmacun")
                .containsEntry("was_correct", false).containsEntry("confidence_level", "low");
        assertThat(rows.get(1)).containsEntry("was_correct", true).containsEntry("confidence_level", "high");
    }

    @Test
    void deletingTheMealKeepsTheFeedbackWithoutTheLink() {
        long p = register("Fib", Role.PATIENT);
        long mealLog = meal(p);
        long id = feedback(p, mealLog, "pizza", "0.42", "low", "lahmacun");

        jdbc.update("DELETE FROM meal_logs WHERE id = ?", mealLog);

        assertThat(jdbc.queryForObject("SELECT meal_log_id FROM ai_feedback WHERE id = ?", Long.class, id)).isNull();
    }

    @Test
    void deletingTheUserDeletesTheirFeedback() {
        long p = register("Fic", Role.PATIENT);
        long id = feedback(p, null, "pizza", "0.42", "low", "lahmacun");

        jdbc.update("DELETE FROM users WHERE id = ?", p);

        assertThat(jdbc.queryForObject("SELECT count(*) FROM ai_feedback WHERE id = ?", Integer.class, id))
                .isZero();
    }

    @Test
    void confidenceMustBeBetweenZeroAndOne() {
        long p = register("Fid", Role.PATIENT);
        assertThatThrownBy(() -> feedback(p, null, "pizza", "1.5", "high", "pizza"))
                .isInstanceOf(DataIntegrityViolationException.class);
    }

    @Test
    void confidenceLevelIsHighMediumOrLow() {
        long p = register("Fie", Role.PATIENT);
        assertThatThrownBy(() -> feedback(p, null, "pizza", "0.5", "HIGH", "pizza"))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ck_ai_feedback_confidence_level");
    }

    @Test
    void predictedFoodMustBeAModelClassName() {
        long p = register("Fif", Role.PATIENT);
        assertThatThrownBy(() -> feedback(p, null, "Pizza Margherita", "0.5", "medium", "pizza"))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ck_ai_feedback_predicted_food");
    }

    @Test
    void anEmptyCorrectionIsRefused() {
        long p = register("Fig", Role.PATIENT);
        assertThatThrownBy(() -> feedback(p, null, "pizza", "0.5", "medium", "  "))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ck_ai_feedback_corrected_food");
    }
}
