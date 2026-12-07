package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.time.Instant;

import com.diamate.backend.entity.FoodCatalogItem;

/** One food_catalog row as the admin's catalog screen shows it. Values are per 100 g. */
public record AdminFoodResponse(Long id, String name, String displayName, BigDecimal kcalPer100g,
        BigDecimal carbsGPer100g, BigDecimal proteinGPer100g, BigDecimal fatGPer100g, BigDecimal defaultServingG, String nutritionSource, boolean verified,
        Integer researchClassId, Instant createdAt) {

    public static AdminFoodResponse from(FoodCatalogItem item) {
        return new AdminFoodResponse(item.getId(), item.getName(), item.getDisplayName(), item.getKcalPer100g(),
                item.getCarbsGPer100g(), item.getProteinGPer100g(), item.getFatGPer100g(), item.getDefaultServingG(), item.getNutritionSource(), item.isVerified(),
                item.getResearchClassId(), item.getCreatedAt());
    }
}
