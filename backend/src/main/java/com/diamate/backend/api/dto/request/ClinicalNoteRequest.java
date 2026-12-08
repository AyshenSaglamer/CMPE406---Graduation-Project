package com.diamate.backend.api.dto.request;

import java.time.LocalDate;

import com.diamate.backend.entity.NoteType;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/**
 * Body of POST (create) and PUT (replace) for clinical notes. visitDate (not in the future) and nextVisitDate (not
 * before visitDate, ck_clinical_notes_next) are checked in the service.
 */
public record ClinicalNoteRequest(

        @NotNull(message = "Visit date is required")
        LocalDate visitDate,

        @NotNull(message = "Note type is required")
        NoteType noteType,

        @NotBlank(message = "Note is required")
        @Size(max = 10000, message = "Note must be at most 10000 characters")
        String note,

        LocalDate nextVisitDate) {
}
