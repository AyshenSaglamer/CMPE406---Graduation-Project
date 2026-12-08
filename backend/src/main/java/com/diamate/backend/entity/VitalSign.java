package com.diamate.backend.entity;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.annotations.SQLRestriction;
import org.hibernate.type.SqlTypes;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Table;

/** Maps vital_signs: blood pressure, heart rate, weight and waist; at least one value (see the CHECKs in V14). */
@Entity
@Table(name = "vital_signs")
@SQLRestriction("deleted_at IS NULL")
public class VitalSign extends PatientLog {

    @Column(name = "measured_at", nullable = false)
    private Instant measuredAt;

    @JdbcTypeCode(SqlTypes.SMALLINT) // the columns are smallint
    @Column(name = "systolic_mmhg")
    private Integer systolicMmhg;

    @JdbcTypeCode(SqlTypes.SMALLINT) // the columns are smallint
    @Column(name = "diastolic_mmhg")
    private Integer diastolicMmhg;

    @JdbcTypeCode(SqlTypes.SMALLINT) // the columns are smallint
    @Column(name = "heart_rate_bpm")
    private Integer heartRateBpm;

    @Column(name = "weight_kg", precision = 5, scale = 1)
    private BigDecimal weightKg;

    @Column(name = "waist_cm", precision = 5, scale = 1)
    private BigDecimal waistCm;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private VitalSource source;

    // Null when the author's account was deleted (ON DELETE SET NULL); such a record belongs to the patient.
    @Column(name = "entered_by", updatable = false)
    private Long enteredBy;

    protected VitalSign() {
        // required by JPA
    }

    public VitalSign(long patientId, UUID clientUuid, VitalSource source, long enteredBy) {
        super(patientId, clientUuid);
        this.source = source;
        this.enteredBy = enteredBy;
    }

    public void update(Instant measuredAt, Integer systolicMmhg, Integer diastolicMmhg, Integer heartRateBpm,
            BigDecimal weightKg, BigDecimal waistCm, String notes) {
        this.measuredAt = measuredAt;
        this.systolicMmhg = systolicMmhg;
        this.diastolicMmhg = diastolicMmhg;
        this.heartRateBpm = heartRateBpm;
        this.weightKg = weightKg;
        this.waistCm = waistCm;
        setNotes(notes);
    }

    public Instant getMeasuredAt() {
        return measuredAt;
    }

    public Integer getSystolicMmhg() {
        return systolicMmhg;
    }

    public Integer getDiastolicMmhg() {
        return diastolicMmhg;
    }

    public Integer getHeartRateBpm() {
        return heartRateBpm;
    }

    public BigDecimal getWeightKg() {
        return weightKg;
    }

    public BigDecimal getWaistCm() {
        return waistCm;
    }

    public VitalSource getSource() {
        return source;
    }

    public Long getEnteredBy() {
        return enteredBy;
    }
}
