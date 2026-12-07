package com.diamate.backend.api.dto.response;

import java.time.Instant;
import java.time.LocalDate;

import com.diamate.backend.entity.Screening;

public record ScreeningResponse(long id, long patientId, String screeningType, LocalDate performedOn, String result,
        String findings, LocalDate nextDueOn, String performedByName, String source, Long enteredBy, String notes,
        Instant createdAt, Instant updatedAt) {

    public static ScreeningResponse from(Screening s) {
        return new ScreeningResponse(s.getId(), s.getPatientId(), s.getScreeningType().name(), s.getPerformedOn(),
                s.getResult().name(), s.getFindings(), s.getNextDueOn(), s.getPerformedByName(),
                s.getSource().name(), s.getEnteredBy(), s.getNotes(), s.getCreatedAt(), s.getUpdatedAt());
    }
}
