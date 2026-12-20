package com.diamate.backend.entity;

import java.time.Instant;

import org.hibernate.annotations.Generated;
import org.hibernate.generator.EventType;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Maps lab_documents: a lab report file (PDF / JPG / PNG) of a patient. The lists never load this entity (they read
 * only the columns they show, LabDocumentRepository.findSummaries), so the file bytes are read only for a download.
 */
@Entity
@Table(name = "lab_documents")
public class LabDocument {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "patient_id", nullable = false, updatable = false)
    private Long patientId;

    @Column(name = "file_name", nullable = false, length = 120, updatable = false)
    private String fileName;

    @Column(name = "content_type", nullable = false, length = 40, updatable = false)
    private String contentType;

    @Column(name = "size_bytes", nullable = false, updatable = false)
    private Integer sizeBytes;

    @Column(nullable = false, updatable = false)
    private byte[] content;

    @Column(name = "taken_at", updatable = false)
    private Instant takenAt;

    // Null when the uploader's account was deleted (ON DELETE SET NULL); such a document belongs to the patient.
    @Column(name = "uploaded_by", updatable = false)
    private Long uploadedBy;

    // Filled by the database (DEFAULT now()).
    @Generated(event = EventType.INSERT)
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    protected LabDocument() {
        // required by JPA
    }

    public LabDocument(long patientId, String fileName, String contentType, byte[] content, Instant takenAt,
            long uploadedBy) {
        this.patientId = patientId;
        this.fileName = fileName;
        this.contentType = contentType;
        this.content = content;
        this.sizeBytes = content.length;
        this.takenAt = takenAt;
        this.uploadedBy = uploadedBy;
    }

    public Long getId() {
        return id;
    }

    public Long getPatientId() {
        return patientId;
    }

    public String getFileName() {
        return fileName;
    }

    public String getContentType() {
        return contentType;
    }

    public Integer getSizeBytes() {
        return sizeBytes;
    }

    public byte[] getContent() {
        return content;
    }

    public Instant getTakenAt() {
        return takenAt;
    }

    public Long getUploadedBy() {
        return uploadedBy;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
