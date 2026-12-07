package com.diamate.backend.ai;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.UUID;

/**
 * Body of ai-service's POST /api/v1/integration/patient-summary (BackendHistoryRequest in
 * ai-service/models/integration_schemas.py). Database access and authorization stay in the backend; the AI service
 * gets only the fields it analyses (no notes, descriptions or other free text).
 *
 * The AI service requires carbsG and durationMinutes: meals without carbs and activities without a duration are left
 * out by the backend (AiService) instead of failing the whole summary.
 *
 * Every timestamp is sent as whole seconds ("2026-10-05T08:00:00Z"). pandas in the AI service guesses one format from
 * the first record and turns records written differently (with a fraction, "...:00.123456Z") into NaT, which fails the
 * whole analysis with 422 "All timestamps must be valid". Seconds are more than enough for the analyses.
 */
public record FastApiPatientSummaryRequest(
        List<Glucose> glucoseLogs,
        List<Meal> mealLogs,
        List<Activity> activityLogs,
        double rangeLow,
        double rangeHigh) {

    public record Glucose(long id, long patientId, int glucoseValue, Instant measurementTime, UUID clientUuid) {
        public Glucose {
            measurementTime = wholeSeconds(measurementTime);
        }
    }

    public record Meal(long id, long patientId, Instant eatenAt, BigDecimal carbsG, UUID clientUuid) {
        public Meal {
            eatenAt = wholeSeconds(eatenAt);
        }
    }

    public record Activity(long id, long patientId, Instant startedAt, BigDecimal durationMinutes, UUID clientUuid) {
        public Activity {
            startedAt = wholeSeconds(startedAt);
        }
    }

    private static Instant wholeSeconds(Instant instant) {
        return instant == null ? null : instant.truncatedTo(ChronoUnit.SECONDS);
    }
}
