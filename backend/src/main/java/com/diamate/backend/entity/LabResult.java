package com.diamate.backend.entity;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import org.hibernate.annotations.SQLRestriction;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Table;

/** Maps lab_results. test_type references lab_test_types.code; the unit is the catalogue's unit. */
@Entity
@Table(name = "lab_results")
@SQLRestriction("deleted_at IS NULL")
public class LabResult extends PatientLog {

    @Column(name = "test_type", nullable = false, length = 40)
    private String testType;

    @Column(nullable = false, precision = 8, scale = 2)
    private BigDecimal value;

    @Column(nullable = false, length = 20)
    private String unit;

    @Column(name = "taken_at", nullable = false)
    private Instant takenAt;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private LabSource source;

    // Null when the author's account was deleted (ON DELETE SET NULL); such a record belongs to the patient.
    @Column(name = "entered_by", updatable = false)
    private Long enteredBy;

    protected LabResult() {
        // required by JPA
    }

    public LabResult(long patientId, UUID clientUuid, LabSource source, long enteredBy) {
        super(patientId, clientUuid);
        this.source = source;
        this.enteredBy = enteredBy;
    }

    public void update(String testType, BigDecimal value, String unit, Instant takenAt, String notes) {
        this.testType = testType;
        this.value = value;
        this.unit = unit;
        this.takenAt = takenAt;
        setNotes(notes);
    }

    public String getTestType() {
        return testType;
    }

    public BigDecimal getValue() {
        return value;
    }

    public String getUnit() {
        return unit;
    }

    public Instant getTakenAt() {
        return takenAt;
    }

    public LabSource getSource() {
        return source;
    }

    public Long getEnteredBy() {
        return enteredBy;
    }
}
