package com.diamate.backend.entity;

import java.time.LocalDate;
import java.util.UUID;

import org.hibernate.annotations.SQLRestriction;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Table;

/** Maps patient_conditions: comorbidities, allergies and family history (see V14 and V15). */
@Entity
@Table(name = "patient_conditions")
@SQLRestriction("deleted_at IS NULL")
public class PatientCondition extends PatientLog {

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private ConditionKind kind;

    @Enumerated(EnumType.STRING)
    @Column(name = "condition_code", length = 30)
    private ConditionCode conditionCode;

    @Column(nullable = false, length = 150)
    private String name;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private ConditionStatus status;

    @Column(name = "since_date")
    private LocalDate sinceDate;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private ClinicalSource source;

    // Null when the author's account was deleted (ON DELETE SET NULL); such a record belongs to the patient.
    @Column(name = "entered_by", updatable = false)
    private Long enteredBy;

    protected PatientCondition() {
        // required by JPA
    }

    public PatientCondition(long patientId, UUID clientUuid, ClinicalSource source, long enteredBy) {
        super(patientId, clientUuid);
        this.source = source;
        this.enteredBy = enteredBy;
    }

    public void update(ConditionKind kind, ConditionCode conditionCode, String name, ConditionStatus status,
            LocalDate sinceDate, String notes) {
        this.kind = kind;
        this.conditionCode = conditionCode;
        this.name = name;
        this.status = status;
        this.sinceDate = sinceDate;
        setNotes(notes);
    }

    public ConditionKind getKind() {
        return kind;
    }

    public ConditionCode getConditionCode() {
        return conditionCode;
    }

    public String getName() {
        return name;
    }

    public ConditionStatus getStatus() {
        return status;
    }

    public LocalDate getSinceDate() {
        return sinceDate;
    }

    public ClinicalSource getSource() {
        return source;
    }

    public Long getEnteredBy() {
        return enteredBy;
    }
}
