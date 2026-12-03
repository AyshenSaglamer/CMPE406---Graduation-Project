package com.diamate.backend.api.dto.response;

import java.time.Instant;

import com.diamate.backend.repository.RecommendationRepository.RecommendationRow;

/** A clinician's note to a patient. readAt: when the patient first opened it (null = unread). */
public record RecommendationResponse(long id, long patientId, long clinicianId, String clinicianFirstName,
        String clinicianLastName, String message, Instant createdAt, Instant readAt) {

    public static RecommendationResponse from(RecommendationRow row) {
        return new RecommendationResponse(row.id(), row.patientId(), row.clinicianId(), row.clinicianFirstName(),
                row.clinicianLastName(), row.message(), row.createdAt(), row.readAt());
    }
}
