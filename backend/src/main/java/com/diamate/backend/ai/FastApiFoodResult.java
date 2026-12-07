package com.diamate.backend.ai;

import java.util.List;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * Raw response returned by the Food Vision FastAPI service.
 *
 * Supports Food Vision Contract 1.2 while keeping backwards-compatible
 * constructors for older backend code and tests.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record FastApiFoodResult(
        Boolean success,

        @JsonProperty("contract_version")
        String contractVersion,

        String model,

        @JsonProperty("model_version")
        String modelVersion,

        @JsonProperty("is_food")
        Boolean isFood,

        @JsonProperty("food_score")
        Double foodScore,

        Quality quality,

        @JsonProperty("confidence_level")
        String confidenceLevel,

        @JsonProperty("top_predictions")
        List<Prediction> topPredictions,

        List<Item> items) {

    /**
     * Backwards-compatible constructor for the older single-food response
     * and existing backend tests.
     */
    public FastApiFoodResult(
            Boolean success,
            String model,
            List<Prediction> topPredictions) {

        this(
                success,
                null,
                model,
                null,
                null,
                null,
                null,
                null,
                topPredictions,
                null
        );
    }

    /**
     * Backwards-compatible constructor for the older multi-food response
     * and existing backend tests.
     */
    public FastApiFoodResult(
            Boolean success,
            String model,
            List<Prediction> topPredictions,
            List<Item> items) {

        this(
                success,
                null,
                model,
                null,
                null,
                null,
                null,
                null,
                topPredictions,
                items
        );
    }

    /**
     * One food prediction returned by ResNet50.
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Prediction(
            String food,
            Double confidence) {
    }

    /**
     * One food region detected in the image.
     *
     * box:
     * [x1, y1, x2, y2], normalized from 0..1.
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Item(
            List<Double> box,

            @JsonProperty("detector_label")
            String detectorLabel,

            @JsonProperty("top_predictions")
            List<Prediction> topPredictions) {
    }

    /**
     * Image-quality information introduced by Food Vision Contract 1.1.
     *
     * issues may contain:
     * - too_dark
     * - too_bright
     * - blurry
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Quality(
            Boolean ok,

            List<String> issues,

            Double brightness,

            @JsonProperty("blur_score")
            Double blurScore) {
    }
}
