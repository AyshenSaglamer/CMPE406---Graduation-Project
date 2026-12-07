package com.diamate.backend.service;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.ClinicalNoteRequest;
import com.diamate.backend.api.dto.response.ClinicalNoteResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.ClinicalNote;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ClinicalNoteRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Visit notes of one patient. Only a clinician with clinical write access creates or changes a note (the controller
 * checks the role); the author is clinician_id. Besides the author, the patient may delete a note whose clinician no
 * longer has clinical write access, or whose clinician account is gone (HealthDataAccess.checkCanChange). Notes have no
 * clientUuid, so a create is never a replay. visitDate and nextVisitDate are calendar dates taken in UTC.
 */
@Service
public class ClinicalNoteService {

    private static final String NOT_FOUND = "Clinical note not found";
    private static final LocalDate EARLIEST = LocalDate.of(1900, 1, 1);

    private final ClinicalNoteRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public ClinicalNoteService(ClinicalNoteRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public ClinicalNoteResponse create(long viewerId, long patientId, ClinicalNoteRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        requireValidDates(request);

        ClinicalNote note = new ClinicalNote(patientId, viewerId);
        apply(note, request);
        ClinicalNote saved = repository.saveAndFlush(note);
        access.recordCreate(viewerId, patientId, PatientDataType.CLINICAL_NOTES, saved.getId());
        return ClinicalNoteResponse.from(saved);
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<ClinicalNoteResponse> list(long viewerId, long patientId, Instant from, Instant to, int page,
            int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        LogRules.Window window = LogRules.window(from, to, page, size, clock, LogRules.CLINICAL_RANGE);
        // visit_date is a date: the window [from, to) of instants becomes the UTC dates from its first to its last
        // instant, both inclusive (a "to" at exactly midnight does not include that day).
        LocalDate fromDate = window.from().atZone(ZoneOffset.UTC).toLocalDate();
        LocalDate toDate = window.to().minusNanos(1).atZone(ZoneOffset.UTC).toLocalDate();
        return PageResponse.from(repository.findInRange(patientId, fromDate, toDate, window.pageable()),
                ClinicalNoteResponse::from);
    }

    // Not @Transactional, like list().
    public ClinicalNoteResponse get(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return ClinicalNoteResponse.from(find(patientId, id));
    }

    @Transactional
    public ClinicalNoteResponse update(long viewerId, long patientId, long id, ClinicalNoteRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        ClinicalNote note = find(patientId, id);
        access.checkCanChange(viewerId, patientId, note.getClinicianId(), false);
        requireValidDates(request);
        apply(note, request);
        // Flush now so the new updated_at (set by a database trigger) is read back into the response.
        ClinicalNote saved = repository.saveAndFlush(note);
        access.recordChange(viewerId, patientId, PatientDataType.CLINICAL_NOTES, id, HealthLogChange.HEALTH_LOG_UPDATED);
        return ClinicalNoteResponse.from(saved);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        ClinicalNote note = find(patientId, id);
        access.checkCanChange(viewerId, patientId, note.getClinicianId(), true);
        note.markDeleted(clock.instant()); // soft delete: an UPDATE on commit, the row stays
        access.recordChange(viewerId, patientId, PatientDataType.CLINICAL_NOTES, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private ClinicalNote find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    /** visitDate: 1900 or later and not after today; nextVisitDate: not before visitDate (ck_clinical_notes_next). */
    private void requireValidDates(ClinicalNoteRequest r) {
        if (r.visitDate().isBefore(EARLIEST)) {
            throw new InvalidFieldException("visitDate", "Date must not be before the year 1900");
        }
        if (r.visitDate().isAfter(LocalDate.ofInstant(clock.instant(), ZoneOffset.UTC))) {
            throw new InvalidFieldException("visitDate", "Date must not be in the future");
        }
        if (r.nextVisitDate() != null && r.nextVisitDate().isBefore(r.visitDate())) {
            throw new InvalidFieldException("nextVisitDate", "Next visit date must not be before the visit date");
        }
    }

    private static void apply(ClinicalNote note, ClinicalNoteRequest r) {
        note.update(r.visitDate(), r.noteType(), LogRules.text(r.note()), r.nextVisitDate());
    }
}
