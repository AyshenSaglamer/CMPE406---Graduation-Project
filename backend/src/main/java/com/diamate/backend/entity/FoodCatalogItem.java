package com.diamate.backend.entity;

import java.math.BigDecimal;
import java.time.Instant;

import org.hibernate.annotations.CreationTimestamp;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Maps food_catalog: the foods the photo model can recognise, with per-100 g nutrition. The Food-101 rows come from
 * Database/sql/08_reference_seed.sql and V10, the 24 Turkish dishes of the model from V9; V13 added protein and fat for
 * all of them and the Turkish dishes' nutrition. An ADMIN adds and edits foods and marks their values verified
 * (FoodCatalogService, /admin/foods). The values are ROUGH ESTIMATES unless verified is true: the app shows them as
 * "approximate" and they are never used for insulin dosing.
 */
@Entity
@Table(name = "food_catalog")
public class FoodCatalogItem {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    /** The model's class name, e.g. apple_pie. Never changed after insert: the photo model's answers point to it. */
    @Column(nullable = false, length = 100, updatable = false)
    private String name;

    @Column(name = "display_name", nullable = false, length = 150)
    private String displayName;

    @Column(name = "kcal_per_100g", precision = 6, scale = 1)
    private BigDecimal kcalPer100g;

    @Column(name = "carbs_g_per_100g", precision = 5, scale = 1)
    private BigDecimal carbsGPer100g;

    @Column(name = "protein_g_per_100g", precision = 5, scale = 1)
    private BigDecimal proteinGPer100g;

    @Column(name = "fat_g_per_100g", precision = 5, scale = 1)
    private BigDecimal fatGPer100g;

    @Column(name = "default_serving_g", precision = 6, scale = 1)
    private BigDecimal defaultServingG;

    @Column(name = "nutrition_source", nullable = false, length = 100)
    private String nutritionSource = "unknown";

    @Column(name = "is_verified", nullable = false)
    private boolean verified;

    /** research.food_classes.class_id for the seeded Food-101 rows; null for a food an admin added. */
    @Column(name = "research_class_id", insertable = false, updatable = false)
    private Integer researchClassId;

    @CreationTimestamp // set on insert, so the 201 answer carries it too
    @Column(name = "created_at", updatable = false)
    private Instant createdAt;

    protected FoodCatalogItem() {
        // required by JPA
    }

    /** A food an ADMIN adds: not verified until an admin checks its values (FoodCatalogService). */
    public static FoodCatalogItem added(String name, String displayName, BigDecimal kcalPer100g,
            BigDecimal carbsGPer100g, BigDecimal proteinGPer100g, BigDecimal fatGPer100g, BigDecimal defaultServingG,
            String nutritionSource) {
        FoodCatalogItem item = new FoodCatalogItem();
        item.name = name;
        item.displayName = displayName;
        item.kcalPer100g = kcalPer100g;
        item.carbsGPer100g = carbsGPer100g;
        item.proteinGPer100g = proteinGPer100g;
        item.fatGPer100g = fatGPer100g;
        item.defaultServingG = defaultServingG;
        item.nutritionSource = nutritionSource;
        return item;
    }

    /** For tests: a row as the seed scripts write it. */
    public FoodCatalogItem(long id, String name, String displayName, BigDecimal kcalPer100g, BigDecimal carbsGPer100g,
            BigDecimal defaultServingG, boolean verified) {
        this(id, name, displayName, kcalPer100g, carbsGPer100g, null, null, defaultServingG, verified);
    }

    /** For tests, with protein and fat. */
    public FoodCatalogItem(long id, String name, String displayName, BigDecimal kcalPer100g, BigDecimal carbsGPer100g,
            BigDecimal proteinGPer100g, BigDecimal fatGPer100g, BigDecimal defaultServingG, boolean verified) {
        this.proteinGPer100g = proteinGPer100g;
        this.fatGPer100g = fatGPer100g;
        this.id = id;
        this.name = name;
        this.displayName = displayName;
        this.kcalPer100g = kcalPer100g;
        this.carbsGPer100g = carbsGPer100g;
        this.defaultServingG = defaultServingG;
        this.verified = verified;
    }

    public Long getId() {
        return id;
    }

    public String getName() {
        return name;
    }

    public String getDisplayName() {
        return displayName;
    }

    public BigDecimal getKcalPer100g() {
        return kcalPer100g;
    }

    public BigDecimal getCarbsGPer100g() {
        return carbsGPer100g;
    }

    public BigDecimal getProteinGPer100g() {
        return proteinGPer100g;
    }

    public BigDecimal getFatGPer100g() {
        return fatGPer100g;
    }

    public BigDecimal getDefaultServingG() {
        return defaultServingG;
    }

    public boolean isVerified() {
        return verified;
    }

    public String getNutritionSource() {
        return nutritionSource;
    }

    public Integer getResearchClassId() {
        return researchClassId;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    /**
     * An admin's edit. A change of calories, carbs, protein, fat or the serving clears verified: the verified values are the ones
     * an admin checked, new ones need a new check. Name and source alone keep it. Returns whether anything changed.
     */
    public boolean edit(String displayName, BigDecimal kcalPer100g, BigDecimal carbsGPer100g,
            BigDecimal proteinGPer100g, BigDecimal fatGPer100g, BigDecimal defaultServingG, String nutritionSource) {
        boolean valuesChanged = !sameNumber(this.kcalPer100g, kcalPer100g) || !sameNumber(this.carbsGPer100g, carbsGPer100g)
                || !sameNumber(this.proteinGPer100g, proteinGPer100g) || !sameNumber(this.fatGPer100g, fatGPer100g)
                || !sameNumber(this.defaultServingG, defaultServingG);
        boolean changed = valuesChanged || !this.displayName.equals(displayName)
                || !this.nutritionSource.equals(nutritionSource);
        this.displayName = displayName;
        this.kcalPer100g = kcalPer100g;
        this.carbsGPer100g = carbsGPer100g;
        this.proteinGPer100g = proteinGPer100g;
        this.fatGPer100g = fatGPer100g;
        this.defaultServingG = defaultServingG;
        this.nutritionSource = nutritionSource;
        if (valuesChanged) {
            this.verified = false;
        }
        return changed;
    }

    /** Calories and carbs are what an admin checks; a food without them has nothing to verify. */
    public boolean hasNutritionValues() {
        return kcalPer100g != null && carbsGPer100g != null;
    }

    public void changeVerified(boolean verified) {
        this.verified = verified;
    }

    // 110 and 110.0 are the same value (BigDecimal.equals would say no).
    private static boolean sameNumber(BigDecimal a, BigDecimal b) {
        return a == null ? b == null : b != null && a.compareTo(b) == 0;
    }
}
