package com.diamate.backend.api.dto.response;

import java.time.Instant;
import java.time.LocalDate;

import com.diamate.backend.entity.ClinicalNote;

/** enteredBy is the clinician who wrote the note (null if that account was deleted); notes have no source. */
public record ClinicalNoteResponse(long id, long patientId, LocalDate visitDate, String noteType, String note,
        LocalDate nextVisitDate, Long enteredBy, Instant createdAt, Instant updatedAt) {

    public static ClinicalNoteResponse from(ClinicalNote n) {
        return new ClinicalNoteResponse(n.getId(), n.getPatientId(), n.getVisitDate(), n.getNoteType().name(),
                n.getNote(), n.getNextVisitDate(), n.getClinicianId(), n.getCreatedAt(), n.getUpdatedAt());
    }
}
