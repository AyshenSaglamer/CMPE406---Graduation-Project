package com.diamate.backend.entity;

import java.time.Instant;
import java.time.LocalDate;

import org.hibernate.annotations.Generated;
import org.hibernate.annotations.SQLRestriction;
import org.hibernate.generator.EventType;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Maps clinical_notes: visit notes written by a clinician (see V14 and V16). Not a PatientLog: the table has no
 * client_uuid and no notes column. The author is clinician_id.
 */
@Entity
@Table(name = "clinical_notes")
@SQLRestriction("deleted_at IS NULL")
public class ClinicalNote {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "patient_id", nullable = false, updatable = false)
    private Long patientId;

    // Null when the clinician's account was deleted (ON DELETE SET NULL); such a note belongs to the patient.
    @Column(name = "clinician_id", updatable = false)
    private Long clinicianId;

    @Column(name = "visit_date", nullable = false)
    private LocalDate visitDate;

    @Enumerated(EnumType.STRING)
    @Column(name = "note_type", nullable = false, length = 20)
    private NoteType noteType;

    @Column(nullable = false, columnDefinition = "text")
    private String note;

    @Column(name = "next_visit_date")
    private LocalDate nextVisitDate;

    // Filled by the database (DEFAULT now()).
    @Generated(event = EventType.INSERT)
    @Column(name = "created_at", nullable = false)
    private Instant createdAt;

    // Filled by the database (DEFAULT now() and trg_clinical_notes_updated).
    @Generated(event = { EventType.INSERT, EventType.UPDATE })
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    @Column(name = "deleted_at")
    private Instant deletedAt;

    protected ClinicalNote() {
        // required by JPA
    }

    public ClinicalNote(long patientId, long clinicianId) {
        this.patientId = patientId;
        this.clinicianId = clinicianId;
    }

    public void update(LocalDate visitDate, NoteType noteType, String note, LocalDate nextVisitDate) {
        this.visitDate = visitDate;
        this.noteType = noteType;
        this.note = note;
        this.nextVisitDate = nextVisitDate;
    }

    public void markDeleted(Instant when) {
        this.deletedAt = when;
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

    public LocalDate getVisitDate() {
        return visitDate;
    }

    public NoteType getNoteType() {
        return noteType;
    }

    public String getNote() {
        return note;
    }

    public LocalDate getNextVisitDate() {
        return nextVisitDate;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }

    public Instant getDeletedAt() {
        return deletedAt;
    }
}
