package com.diamate.backend.entity;

import java.math.BigDecimal;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Maps lab_test_types: the catalogue of lab tests. Read-only (the application role may not change the table). */
@Entity
@Table(name = "lab_test_types")
public class LabTestType {

    @Id
    @Column(length = 40)
    private String code;

    @Column(name = "display_name_tr", nullable = false)
    private String displayNameTr;

    @Column(name = "display_name_en", nullable = false)
    private String displayNameEn;

    @Column(nullable = false, length = 20)
    private String category;

    @Column(name = "default_unit", nullable = false, length = 20)
    private String defaultUnit;

    @Column(name = "target_min")
    private BigDecimal targetMin;

    @Column(name = "target_max")
    private BigDecimal targetMax;

    @Column(name = "target_note", columnDefinition = "text")
    private String targetNote;

    @Column(name = "sort_order", nullable = false)
    private short sortOrder;

    protected LabTestType() {
        // required by JPA
    }

    public String getCode() {
        return code;
    }

    public String getDisplayNameTr() {
        return displayNameTr;
    }

    public String getDisplayNameEn() {
        return displayNameEn;
    }

    public String getCategory() {
        return category;
    }

    public String getDefaultUnit() {
        return defaultUnit;
    }

    public BigDecimal getTargetMin() {
        return targetMin;
    }

    public BigDecimal getTargetMax() {
        return targetMax;
    }

    public String getTargetNote() {
        return targetNote;
    }

    public short getSortOrder() {
        return sortOrder;
    }
}
