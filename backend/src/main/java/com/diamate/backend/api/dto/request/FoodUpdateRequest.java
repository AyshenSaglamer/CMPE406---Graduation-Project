package com.diamate.backend.api.dto.request;

import java.math.BigDecimal;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/**
 * PUT /admin/foods/{id}: every editable field (a missing value clears it). The machine name cannot change. Changing
 * calories, carbs, protein, fat or the serving clears "verified" (FoodCatalogItem.edit). nutritionSource defaults to "admin".
 */
public record FoodUpdateRequest(

        @NotBlank(message = "Display name is required")
        @Size(max = 150, message = "Display name must be at most 150 characters")
        String displayName,

        @DecimalMin(value = "0", message = "Calories must be 0 or more")
        @DecimalMax(value = "900", message = "Calories must be at most 900 per 100 g")
        @Digits(integer = 3, fraction = 1, message = "Calories can have at most 1 decimal place")
        BigDecimal kcalPer100g,

        @DecimalMin(value = "0", message = "Carbs must be 0 or more")
        @DecimalMax(value = "100", message = "Carbs must be at most 100 g per 100 g")
        @Digits(integer = 3, fraction = 1, message = "Carbs can have at most 1 decimal place")
        BigDecimal carbsGPer100g,

        @DecimalMin(value = "0", message = "Protein must be 0 or more")
        @DecimalMax(value = "100", message = "Protein must be at most 100 g per 100 g")
        @Digits(integer = 3, fraction = 1, message = "Protein can have at most 1 decimal place")
        BigDecimal proteinGPer100g,

        @DecimalMin(value = "0", message = "Fat must be 0 or more")
        @DecimalMax(value = "100", message = "Fat must be at most 100 g per 100 g")
        @Digits(integer = 3, fraction = 1, message = "Fat can have at most 1 decimal place")
        BigDecimal fatGPer100g,

        @DecimalMin(value = "1", message = "Serving must be at least 1 g")
        @DecimalMax(value = "5000", message = "Serving must be at most 5000 g")
        @Digits(integer = 4, fraction = 1, message = "Serving can have at most 1 decimal place")
        BigDecimal defaultServingG,

        @Size(max = 100, message = "Nutrition source must be at most 100 characters")
        String nutritionSource) {
}
