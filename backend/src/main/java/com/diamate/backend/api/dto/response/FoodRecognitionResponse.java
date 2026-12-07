package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.util.List;

/**
 * Answer of POST /api/v1/ai/food: what the photo model thinks is on the plate,
 * together with approximate nutrition from food_catalog.
 *
 * Nothing is saved automatically. The patient must confirm or correct the food
 * and amount before a meal is saved.
 *
 * Contract 1.2 fields:
 * - modelVersion: exact Food Vision model version.
 * - contractVersion: Food Vision response contract version.
 * - isFood: whether the uploaded image appears to contain food.
 * - foodScore: score used for the food / non-food decision.
 * - confidenceLevel: high / medium / low.
 * - quality: image quality information.
 *
 * Existing backend fields:
 * - model: model architecture, e.g. ResNet50.
 * - lowConfidence: true when the best prediction is below 50%.
 * - requiresConfirmation: always true.
 * - predictions: whole-photo predictions.
 * - multipleFoods: true when multiple food regions were detected.
 * - items: detected food regions and their predictions.
 * - note: safety information shown to the patient.
 */
public record FoodRecognitionResponse(
        String model,
        String modelVersion,
        String contractVersion,
        Boolean isFood,
        Double foodScore,
        String confidenceLevel,
        Quality quality,
        boolean lowConfidence,
        boolean requiresConfirmation,
        List<Prediction> predictions,
        boolean multipleFoods,
        List<DetectedFood> items,
        String note) {

    /**
     * Backwards-compatible constructor for older backend code and tests.
     */
    public FoodRecognitionResponse(
            String model,
            boolean lowConfidence,
            boolean requiresConfirmation,
            List<Prediction> predictions,
            String note) {

        this(
                model,
                null,
                null,
                null,
                null,
                null,
                null,
                lowConfidence,
                requiresConfirmation,
                predictions,
                false,
                List.of(),
                note
        );
    }

    /**
     * Image quality information returned by Food Vision Contract 1.2.
     *
     * - ok: true when there are no quality issues.
     * - issues: too_dark, too_bright and/or blurry.
     * - brightness: average image brightness from 0..1.
     * - blurScore: Laplacian variance used to detect blurry images.
     */
    public record Quality(
            Boolean ok,
            List<String> issues,
            Double brightness,
            Double blurScore) {
    }

    /**
     * One food prediction.
     *
     * - food: model class name, e.g. "apple_pie".
     * - displayName: human-readable food name.
     * - confidence: prediction confidence from 0..1.
     * - foodCatalogId: food_catalog.id, null when unavailable.
     * - nutrition values are approximate and must not be used for insulin dosing.
     */
    public record Prediction(
            String food,
            String displayName,
            double confidence,
            Long foodCatalogId,
            BigDecimal kcalPer100g,
            BigDecimal carbsGPer100g,
            BigDecimal proteinGPer100g,
            BigDecimal fatGPer100g,
            BigDecimal typicalServingG,
            BigDecimal carbsGPerServing,
            BigDecimal kcalPerServing,
            BigDecimal proteinGPerServing,
            BigDecimal fatGPerServing,
            List<PortionOption> portionOptions,
            boolean nutritionVerified) {
    }

    /**
     * A suggested portion size.
     *
     * SMALL  = half of the typical serving.
     * MEDIUM = typical serving.
     * LARGE  = one and a half typical servings.
     */
    public record PortionOption(
            String size,
            BigDecimal grams,
            BigDecimal carbsG,
            BigDecimal kcal,
            BigDecimal proteinG,
            BigDecimal fatG) {
    }

    /**
     * One detected food region.
     *
     * box = [x1, y1, x2, y2], normalized to 0..1.
     * lowConfidence is true when the best prediction for this region is < 0.50.
     */
    public record DetectedFood(
            List<Double> box,
            boolean lowConfidence,
            List<Prediction> predictions) {
    }
}
