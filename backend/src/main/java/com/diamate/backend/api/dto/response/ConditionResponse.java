package com.diamate.backend.api.dto.response;

import java.time.Instant;
import java.time.LocalDate;

import com.diamate.backend.entity.PatientCondition;

public record ConditionResponse(long id, long patientId, String kind, String conditionCode, String name, String status,
        LocalDate sinceDate, String notes, String source, Long enteredBy, Instant createdAt, Instant updatedAt) {

    public static ConditionResponse from(PatientCondition c) {
        return new ConditionResponse(c.getId(), c.getPatientId(), c.getKind().name(),
                c.getConditionCode() == null ? null : c.getConditionCode().name(), c.getName(),
                c.getStatus().name(), c.getSinceDate(), c.getNotes(), c.getSource().name(), c.getEnteredBy(),
                c.getCreatedAt(), c.getUpdatedAt());
    }
}
