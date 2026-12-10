package com.diamate.backend.api.dto.request;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import com.diamate.backend.entity.MealType;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/**
 * Body of POST / PUT for meal logs. Nutrition values are optional (the patient may only know the carbs).
 * One decimal place, like the numeric(…,1) columns of meal_logs.
 */
public record MealLogRequest(

        @NotNull(message = "Meal type is required")
        MealType mealType, // BREAKFAST, LUNCH, DINNER, SNACK, OTHER

        @NotNull(message = "Meal time is required")
        Instant eatenAt,

        @Size(max = 1000, message = "Description must be at most 1000 characters")
        String description,

        @DecimalMin(value = "0", message = "Carbs must be 0 or more")
        @DecimalMax(value = "1000", message = "Carbs must be at most 1000 g")
        @Digits(integer = 4, fraction = 1, message = "Carbs can have at most 1 decimal place")
        BigDecimal carbsG,

        @DecimalMin(value = "0", message = "Calories must be 0 or more")
        @DecimalMax(value = "10000", message = "Calories must be at most 10000 kcal")
        @Digits(integer = 5, fraction = 1, message = "Calories can have at most 1 decimal place")
        BigDecimal caloriesKcal,

        @DecimalMin(value = "0", message = "Protein must be 0 or more")
        @DecimalMax(value = "1000", message = "Protein must be at most 1000 g")
        @Digits(integer = 4, fraction = 1, message = "Protein can have at most 1 decimal place")
        BigDecimal proteinG,

        @DecimalMin(value = "0", message = "Fat must be 0 or more")
        @DecimalMax(value = "1000", message = "Fat must be at most 1000 g")
        @Digits(integer = 4, fraction = 1, message = "Fat can have at most 1 decimal place")
        BigDecimal fatG,

        @Size(max = 1000, message = "Notes must be at most 1000 characters")
        String notes,

        // MANUAL (default), AI_ASSISTANT or AI_PHOTO. Kept on PUT: where a log came from never changes.
        MealEntrySource source,

        // Only with source AI_PHOTO: the photo model's confidence (0..1) for the food the patient confirmed, as
        // returned by POST /api/v1/ai/food. Optional there; kept on PUT, like source.
        @DecimalMin(value = "0", message = "AI confidence must be between 0 and 1")
        @DecimalMax(value = "1", message = "AI confidence must be between 0 and 1")
        @Digits(integer = 1, fraction = 3, message = "AI confidence can have at most 3 decimal places")
        BigDecimal aiConfidence,

        UUID clientUuid,

        // Only on POST: the foods the patient confirmed or corrected after a meal photo (one per food, at most 10),
        // saved to ai_feedback with this meal to measure the photo model. Any source: a patient who typed the food
        // instead of picking a guess saves a MANUAL meal, and that correction counts most. Ignored on PUT and when the
        // same clientUuid was already saved.
        @Size(max = 10, message = "At most 10 AI feedback items")
        List<@Valid @NotNull(message = "AI feedback item is required") AiFeedbackRequest> aiFeedback) {

    /** Without photo feedback (manual entries, the assistant, tests). */
    public MealLogRequest(MealType mealType, Instant eatenAt, String description, BigDecimal carbsG,
            BigDecimal caloriesKcal, BigDecimal proteinG, BigDecimal fatG, String notes, MealEntrySource source,
            BigDecimal aiConfidence, UUID clientUuid) {
        this(mealType, eatenAt, description, carbsG, caloriesKcal, proteinG, fatG, notes, source, aiConfidence,
                clientUuid, null);
    }
}
