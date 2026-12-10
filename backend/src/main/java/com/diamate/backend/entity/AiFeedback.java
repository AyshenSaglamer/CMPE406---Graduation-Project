package com.diamate.backend.entity;

import java.math.BigDecimal;
import java.time.Instant;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Maps ai_feedback (V17): one confirmed or corrected food photo guess. Written once, never changed. */
@Entity
@Table(name = "ai_feedback")
public class AiFeedback {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "user_id", nullable = false, updatable = false)
    private long userId;

    @Column(name = "meal_log_id", updatable = false)
    private Long mealLogId;

    @Column(name = "predicted_food", nullable = false, length = 100, updatable = false)
    private String predictedFood;

    @Column(nullable = false, precision = 5, scale = 4, updatable = false)
    private BigDecimal confidence;

    /** high / medium / low, as in the contract. */
    @Column(name = "confidence_level", nullable = false, length = 10, updatable = false)
    private String confidenceLevel;

    @Column(name = "is_food", nullable = false, updatable = false)
    private boolean food;

    @Column(name = "food_score", precision = 5, scale = 4, updatable = false)
    private BigDecimal foodScore;

    @Column(name = "corrected_food", nullable = false, length = 150, updatable = false)
    private String correctedFood;

    /** Computed by the database (predicted_food = corrected_food). */
    @Column(name = "was_correct", insertable = false, updatable = false)
    private Boolean wasCorrect;

    @Column(name = "model_version", length = 64, updatable = false)
    private String modelVersion;

    @Column(name = "created_at", nullable = false, insertable = false, updatable = false)
    private Instant createdAt;

    protected AiFeedback() {
        // required by JPA
    }

    public AiFeedback(long userId, Long mealLogId, String predictedFood, BigDecimal confidence,
            String confidenceLevel, boolean food, BigDecimal foodScore, String correctedFood, String modelVersion) {
        this.userId = userId;
        this.mealLogId = mealLogId;
        this.predictedFood = predictedFood;
        this.confidence = confidence;
        this.confidenceLevel = confidenceLevel;
        this.food = food;
        this.foodScore = foodScore;
        this.correctedFood = correctedFood;
        this.modelVersion = modelVersion;
    }

    public Long getId() {
        return id;
    }

    public long getUserId() {
        return userId;
    }

    public Long getMealLogId() {
        return mealLogId;
    }

    public String getPredictedFood() {
        return predictedFood;
    }

    public BigDecimal getConfidence() {
        return confidence;
    }

    public String getConfidenceLevel() {
        return confidenceLevel;
    }

    public boolean isFood() {
        return food;
    }

    public BigDecimal getFoodScore() {
        return foodScore;
    }

    public String getCorrectedFood() {
        return correctedFood;
    }

    public Boolean getWasCorrect() {
        return wasCorrect;
    }

    public String getModelVersion() {
        return modelVersion;
    }
}
