package com.diamate.backend.api.dto.response;

import java.time.Instant;

import com.diamate.backend.entity.ClinicalEvent;

public record ClinicalEventResponse(long id, long patientId, String eventType, Instant occurredAt, Instant endedAt,
        boolean requiredAssistance, Integer glucoseValueMgdl, String hospitalName, String source, Long enteredBy,
        String notes, Instant createdAt, Instant updatedAt) {

    public static ClinicalEventResponse from(ClinicalEvent e) {
        return new ClinicalEventResponse(e.getId(), e.getPatientId(), e.getEventType().name(), e.getOccurredAt(),
                e.getEndedAt(), e.isRequiredAssistance(), e.getGlucoseValueMgdl(), e.getHospitalName(),
                e.getSource().name(), e.getEnteredBy(), e.getNotes(), e.getCreatedAt(), e.getUpdatedAt());
    }
}
