package com.diamate.backend.entity;

import java.time.LocalDate;
import java.util.UUID;

import org.hibernate.annotations.SQLRestriction;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Table;

/** Maps screenings: periodic complication screenings with the date the next one is due (see V14 and V15). */
@Entity
@Table(name = "screenings")
@SQLRestriction("deleted_at IS NULL")
public class Screening extends PatientLog {

    @Enumerated(EnumType.STRING)
    @Column(name = "screening_type", nullable = false, length = 30)
    private ScreeningType screeningType;

    @Column(name = "performed_on", nullable = false)
    private LocalDate performedOn;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private ScreeningResult result;

    @Column(columnDefinition = "text")
    private String findings;

    @Column(name = "next_due_on")
    private LocalDate nextDueOn;

    @Column(name = "performed_by_name", length = 100)
    private String performedByName;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private ClinicalSource source;

    // Null when the author's account was deleted (ON DELETE SET NULL); such a record belongs to the patient.
    @Column(name = "entered_by", updatable = false)
    private Long enteredBy;

    protected Screening() {
        // required by JPA
    }

    public Screening(long patientId, UUID clientUuid, ClinicalSource source, long enteredBy) {
        super(patientId, clientUuid);
        this.source = source;
        this.enteredBy = enteredBy;
    }

    public void update(ScreeningType screeningType, LocalDate performedOn, ScreeningResult result, String findings,
            LocalDate nextDueOn, String performedByName, String notes) {
        this.screeningType = screeningType;
        this.performedOn = performedOn;
        this.result = result;
        this.findings = findings;
        this.nextDueOn = nextDueOn;
        this.performedByName = performedByName;
        setNotes(notes);
    }

    public ScreeningType getScreeningType() {
        return screeningType;
    }

    public LocalDate getPerformedOn() {
        return performedOn;
    }

    public ScreeningResult getResult() {
        return result;
    }

    public String getFindings() {
        return findings;
    }

    public LocalDate getNextDueOn() {
        return nextDueOn;
    }

    public String getPerformedByName() {
        return performedByName;
    }

    public ClinicalSource getSource() {
        return source;
    }

    public Long getEnteredBy() {
        return enteredBy;
    }
}
