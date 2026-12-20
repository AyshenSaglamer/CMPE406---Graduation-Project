package com.diamate.backend.api.dto.response;

import java.time.Instant;

import com.diamate.backend.entity.LabDocument;

/** A lab report file without its bytes (GET .../lab-documents/{id}/file downloads the file). */
public record LabDocumentResponse(long id, long patientId, String fileName, String contentType, int sizeBytes,
        Instant takenAt, Long uploadedBy, Instant createdAt) {

    public static LabDocumentResponse from(LabDocument d) {
        return new LabDocumentResponse(d.getId(), d.getPatientId(), d.getFileName(), d.getContentType(),
                d.getSizeBytes(), d.getTakenAt(), d.getUploadedBy(), d.getCreatedAt());
    }
}
