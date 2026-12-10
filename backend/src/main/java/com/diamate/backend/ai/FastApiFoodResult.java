package com.diamate.backend.ai;

import java.util.List;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * Answer of food-vision-service's POST /predict-food (ResNet50 trained on Food-101 + 24 Turkish dishes, YOLO for the
 * food regions):
 * {"success": true, "model": "ResNet50", "predicted_food": "pizza", "confidence": 0.91,
 *  "top_predictions": [{"food": "pizza", "confidence": 0.91}, ...],
 *  "items": [{"box": [0.05, 0.17, 0.27, 0.81], "detector_label": "sandwich", "detector_confidence": 0.88,
 *             "top_predictions": [{"food": "hamburger", "confidence": 0.99}, ...]}, ...],
 *  "multiple_foods": true, "requires_user_confirmation": true}.
 * predicted_food / confidence repeat the first of top_predictions and are not read. items is missing (null) from an
 * older service and empty when the service found no separate food regions.
 *
 * Contract 1.1 / 1.2 (food-vision-service/CONTRACT.md) adds, all missing = null from an older service:
 * {"is_food": true, "food_score": 0.97,
 *  "quality": {"ok": true, "issues": ["too_dark" | "too_bright" | "blurry"], "brightness": 0.42, "blur_score": 180.5},
 *  "confidence_level": "high" | "medium" | "low", "model_version": "resnet50-3bc8900d", "contract_version": "1.2"}.
 * A photo that is not food or is too dark / bright / blurry is still a 200 with every field set, guesses included (a
 * 4xx is only a broken request), so the backend reads is_food and quality.ok: see photoUsable().
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record FastApiFoodResult(Boolean success, String model,
        @JsonProperty("top_predictions") List<Prediction> topPredictions, List<Item> items,
        @JsonProperty("is_food") Boolean isFood, @JsonProperty("food_score") Double foodScore, Quality quality,
        @JsonProperty("confidence_level") String confidenceLevel, @JsonProperty("model_version") String modelVersion,
        @JsonProperty("contract_version") String contractVersion) {

    /** For an older service (and tests) without items. */
    public FastApiFoodResult(Boolean success, String model, List<Prediction> topPredictions) {
        this(success, model, topPredictions, null);
    }

    /** For a contract 1.0 service (and tests) without the food and quality flags. */
    public FastApiFoodResult(Boolean success, String model, List<Prediction> topPredictions, List<Item> items) {
        this(success, model, topPredictions, items, null, null, null, null, null, null);
    }

    /** false only when the service said the photo is not food; true when it said nothing (contract 1.0). */
    public boolean food() {
        return !Boolean.FALSE.equals(isFood);
    }

    /** false only when the service said the photo is too dark / bright / blurry; true when it said nothing. */
    public boolean qualityOk() {
        return quality == null || !Boolean.FALSE.equals(quality.ok());
    }

    /** The guesses are worth showing: the photo is food and its quality is good enough (as far as the service said). */
    public boolean photoUsable() {
        return food() && qualityOk();
    }

    /**
     * The photo's quality as the service measured it. issues: "too_dark", "too_bright", "blurry" (empty when ok).
     * brightness: 0..1; blurScore: variance of the Laplacian, higher = sharper.
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Quality(Boolean ok, List<String> issues, Double brightness,
            @JsonProperty("blur_score") Double blurScore) {
    }

    /** food: the model's class name, e.g. "apple_pie" or "lahmacun" (= food_catalog.name). */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Prediction(String food, Double confidence) {
    }

    /**
     * One food region of the photo. box: [x1, y1, x2, y2], each 0..1 of the photo's width / height. detectorLabel:
     * what the region detector saw ("bowl", "pizza"); the food itself is in topPredictions.
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Item(List<Double> box, @JsonProperty("detector_label") String detectorLabel,
            @JsonProperty("top_predictions") List<Prediction> topPredictions) {
    }
}
