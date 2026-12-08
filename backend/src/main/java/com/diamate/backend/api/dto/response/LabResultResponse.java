package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.time.Instant;

import com.diamate.backend.entity.LabResult;

public record LabResultResponse(long id, long patientId, String testType, BigDecimal value, String unit,
        Instant takenAt, String notes, String source, Long enteredBy, Instant createdAt, Instant updatedAt) {

    public static LabResultResponse from(LabResult r) {
        return new LabResultResponse(r.getId(), r.getPatientId(), r.getTestType(), r.getValue(), r.getUnit(),
                r.getTakenAt(), r.getNotes(), r.getSource().name(), r.getEnteredBy(), r.getCreatedAt(),
                r.getUpdatedAt());
    }
}
