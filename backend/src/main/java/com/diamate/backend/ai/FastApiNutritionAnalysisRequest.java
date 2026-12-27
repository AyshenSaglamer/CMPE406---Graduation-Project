package com.diamate.backend.ai;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

/**
 * Body of ai-service's POST
 * /api/v1/integration/patient-nutrition-analysis.
 *
 * Database access and authorization remain in the Spring Boot
 * backend. The AI service receives only the structured meal
 * nutrition fields required for descriptive nutrition analysis.
 *
 * periodEnd is the last day of the period (null: the day of the latest meal). eatenAt keeps the app's time zone, so
 * the AI service groups the meals by the patient's days, not by UTC days.
 */
public record FastApiNutritionAnalysisRequest(
        List<Meal> mealLogs,
        int periodDays,
        LocalDate periodEnd) {

    public record Meal(
            long id,
            long patientId,
            OffsetDateTime eatenAt,
            BigDecimal carbsG,
            BigDecimal caloriesKcal,
            BigDecimal proteinG,
            BigDecimal fatG,
            UUID clientUuid) {
    }
}
