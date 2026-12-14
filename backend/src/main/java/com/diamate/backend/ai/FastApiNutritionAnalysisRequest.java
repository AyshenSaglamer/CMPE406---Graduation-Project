package com.diamate.backend.ai;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

/**
 * Body of ai-service's POST
 * /api/v1/integration/patient-nutrition-analysis.
 *
 * Database access and authorization remain in the Spring Boot
 * backend. The AI service receives only the structured meal
 * nutrition fields required for descriptive nutrition analysis.
 */
public record FastApiNutritionAnalysisRequest(
        List<Meal> mealLogs,
        int periodDays) {

    public record Meal(
            long id,
            long patientId,
            Instant eatenAt,
            BigDecimal carbsG,
            BigDecimal caloriesKcal,
            BigDecimal proteinG,
            BigDecimal fatG,
            UUID clientUuid) {
    }
}
