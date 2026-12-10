package com.diamate.backend.api.dto.request;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * One food the patient confirmed or corrected after a meal photo, sent with the meal (MealLogRequest.aiFeedback) and
 * saved to ai_feedback. The values are copied from the POST /api/v1/ai/food answer, except correctedFood.
 *
 * - predictedFood: the guess shown to the patient (Prediction.food, e.g. "pizza"); confidence: its confidence.
 * - confidenceLevel: the answer's HIGH / MEDIUM / LOW; worked out from confidence when missing.
 * - isFood, foodScore, modelVersion: the answer's fields of the same name (isFood true when missing).
 * - correctedFood: what the patient said it was: the same as predictedFood when they confirmed the guess, another
 *   class name when they picked one from the list or the catalog, or the typed name.
 */
public record AiFeedbackRequest(

        @NotNull(message = "Predicted food is required")
        @Pattern(regexp = "[a-z0-9_]{1,100}", message = "Predicted food must be a model class name, e.g. apple_pie")
        String predictedFood,

        @NotNull(message = "Confidence is required")
        @DecimalMin(value = "0", message = "Confidence must be between 0 and 1")
        @DecimalMax(value = "1", message = "Confidence must be between 0 and 1")
        Double confidence,

        @Pattern(regexp = "HIGH|MEDIUM|LOW", message = "Confidence level must be HIGH, MEDIUM or LOW")
        String confidenceLevel,

        Boolean isFood,

        @DecimalMin(value = "0", message = "Food score must be between 0 and 1")
        @DecimalMax(value = "1", message = "Food score must be between 0 and 1")
        Double foodScore,

        @NotBlank(message = "Corrected food is required")
        @Size(max = 150, message = "Corrected food must be at most 150 characters")
        String correctedFood,

        @Pattern(regexp = "[A-Za-z0-9._-]{1,64}", message = "Model version is not valid")
        String modelVersion) {
}
