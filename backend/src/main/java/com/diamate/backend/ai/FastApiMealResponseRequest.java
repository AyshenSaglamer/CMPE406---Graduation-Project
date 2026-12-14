package com.diamate.backend.ai;

import java.util.List;

/**
 * Body of ai-service's POST /api/v1/integration/patient-meal-response (BackendMealResponseRequest in
 * ai-service/models/integration_schemas.py): one meal and the patient's glucose readings around it. The AI service
 * picks the reading before the meal and the one about two hours after it.
 */
public record FastApiMealResponseRequest(
        FastApiNutritionAnalysisRequest.Meal meal,
        List<FastApiPatientSummaryRequest.Glucose> glucoseLogs) {
}
