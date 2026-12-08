package com.diamate.backend.entity;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

import org.hibernate.annotations.Generated;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.generator.EventType;
import org.hibernate.type.SqlTypes;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Maps treatment_plans (baseline 06 and V14). A plan is never edited: a new plan closes the active ones. The author is
 * clinician_id (null if that account was deleted).
 */
@Entity
@Table(name = "treatment_plans")
public class TreatmentPlan {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "patient_id", nullable = false, updatable = false)
    private Long patientId;

    @Column(name = "clinician_id", updatable = false)
    private Long clinicianId;

    @JdbcTypeCode(SqlTypes.SMALLINT) // the columns are smallint
    @Column(name = "target_glucose_min")
    private Integer targetGlucoseMin;

    @JdbcTypeCode(SqlTypes.SMALLINT)
    @Column(name = "target_glucose_max")
    private Integer targetGlucoseMax;

    @Column(name = "target_hba1c_pct", precision = 3, scale = 1)
    private BigDecimal targetHba1cPct;

    @Column(name = "carb_ratio_g_per_unit", precision = 5, scale = 1)
    private BigDecimal carbRatioGPerUnit;

    @Column(name = "correction_factor_mgdl_per_unit", precision = 5, scale = 1)
    private BigDecimal correctionFactorMgdlPerUnit;

    @Column(name = "basal_units_per_day", precision = 6, scale = 2)
    private BigDecimal basalUnitsPerDay;

    @Column(name = "prescribed_insulin", length = 200)
    private String prescribedInsulin;

    @Column(columnDefinition = "text")
    private String notes;

    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;

    @Column(name = "end_date")
    private LocalDate endDate;

    @Column(name = "is_active", nullable = false)
    private boolean active = true;

    // Filled by the database (DEFAULT now()).
    @Generated(event = EventType.INSERT)
    @Column(name = "created_at", nullable = false)
    private Instant createdAt;

    // Filled by the database (DEFAULT now() and trg_treatment_plans_updated).
    @Generated(event = { EventType.INSERT, EventType.UPDATE })
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected TreatmentPlan() {
        // required by JPA
    }

    public TreatmentPlan(long patientId, long clinicianId, LocalDate startDate) {
        this.patientId = patientId;
        this.clinicianId = clinicianId;
        this.startDate = startDate;
    }

    public void setDetails(Integer targetGlucoseMin, Integer targetGlucoseMax, BigDecimal targetHba1cPct,
            BigDecimal carbRatioGPerUnit, BigDecimal correctionFactorMgdlPerUnit, BigDecimal basalUnitsPerDay,
            String prescribedInsulin, String notes) {
        this.targetGlucoseMin = targetGlucoseMin;
        this.targetGlucoseMax = targetGlucoseMax;
        this.targetHba1cPct = targetHba1cPct;
        this.carbRatioGPerUnit = carbRatioGPerUnit;
        this.correctionFactorMgdlPerUnit = correctionFactorMgdlPerUnit;
        this.basalUnitsPerDay = basalUnitsPerDay;
        this.prescribedInsulin = prescribedInsulin;
        this.notes = notes;
    }

    public Long getId() {
        return id;
    }

    public Long getPatientId() {
        return patientId;
    }

    public Long getClinicianId() {
        return clinicianId;
    }

    public Integer getTargetGlucoseMin() {
        return targetGlucoseMin;
    }

    public Integer getTargetGlucoseMax() {
        return targetGlucoseMax;
    }

    public BigDecimal getTargetHba1cPct() {
        return targetHba1cPct;
    }

    public BigDecimal getCarbRatioGPerUnit() {
        return carbRatioGPerUnit;
    }

    public BigDecimal getCorrectionFactorMgdlPerUnit() {
        return correctionFactorMgdlPerUnit;
    }

    public BigDecimal getBasalUnitsPerDay() {
        return basalUnitsPerDay;
    }

    public String getPrescribedInsulin() {
        return prescribedInsulin;
    }

    public String getNotes() {
        return notes;
    }

    public LocalDate getStartDate() {
        return startDate;
    }

    public LocalDate getEndDate() {
        return endDate;
    }

    public boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
