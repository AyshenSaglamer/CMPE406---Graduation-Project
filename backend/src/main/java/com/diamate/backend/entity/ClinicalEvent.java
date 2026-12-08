package com.diamate.backend.entity;

import java.time.Instant;
import java.util.UUID;

import org.hibernate.annotations.SQLRestriction;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Table;

/** Maps clinical_events: severe hypoglycemia, DKA, HHS, emergency visits and hospital stays (see V14). */
@Entity
@Table(name = "clinical_events")
@SQLRestriction("deleted_at IS NULL")
public class ClinicalEvent extends PatientLog {

    @Enumerated(EnumType.STRING)
    @Column(name = "event_type", nullable = false, length = 30)
    private ClinicalEventType eventType;

    @Column(name = "occurred_at", nullable = false)
    private Instant occurredAt;

    @Column(name = "ended_at")
    private Instant endedAt;

    @Column(name = "required_assistance", nullable = false)
    private boolean requiredAssistance;

    @Column(name = "glucose_value_mgdl") // integer column
    private Integer glucoseValueMgdl;

    @Column(name = "hospital_name", length = 150)
    private String hospitalName;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private ClinicalSource source;

    // Null when the author's account was deleted (ON DELETE SET NULL); such a record belongs to the patient.
    @Column(name = "entered_by", updatable = false)
    private Long enteredBy;

    protected ClinicalEvent() {
        // required by JPA
    }

    public ClinicalEvent(long patientId, UUID clientUuid, ClinicalSource source, long enteredBy) {
        super(patientId, clientUuid);
        this.source = source;
        this.enteredBy = enteredBy;
    }

    public void update(ClinicalEventType eventType, Instant occurredAt, Instant endedAt, boolean requiredAssistance,
            Integer glucoseValueMgdl, String hospitalName, String notes) {
        this.eventType = eventType;
        this.occurredAt = occurredAt;
        this.endedAt = endedAt;
        this.requiredAssistance = requiredAssistance;
        this.glucoseValueMgdl = glucoseValueMgdl;
        this.hospitalName = hospitalName;
        setNotes(notes);
    }

    public ClinicalEventType getEventType() {
        return eventType;
    }

    public Instant getOccurredAt() {
        return occurredAt;
    }

    public Instant getEndedAt() {
        return endedAt;
    }

    public boolean isRequiredAssistance() {
        return requiredAssistance;
    }

    public Integer getGlucoseValueMgdl() {
        return glucoseValueMgdl;
    }

    public String getHospitalName() {
        return hospitalName;
    }

    public ClinicalSource getSource() {
        return source;
    }

    public Long getEnteredBy() {
        return enteredBy;
    }
}
