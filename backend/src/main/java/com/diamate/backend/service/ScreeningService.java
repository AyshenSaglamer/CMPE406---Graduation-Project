package com.diamate.backend.service;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.ScreeningRequest;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.ScreeningResponse;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.Screening;
import com.diamate.backend.entity.ScreeningType;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ScreeningRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Screenings of one patient. Same pattern as the lab results and vital signs: clinical write access, the ownership
 * rule for changes (HealthDataAccess.checkCanChange), the server-chosen source (CLINICIAN for a clinician, otherwise
 * MANUAL), then the rules. The dates (performedOn, nextDueOn) are calendar dates, taken in UTC like the rest of the
 * API's times.
 */
@Service
public class ScreeningService {

    private static final String NOT_FOUND = "Screening not found";
    private static final LocalDate EARLIEST = LocalDate.of(1900, 1, 1);

    private final ScreeningRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public ScreeningService(ScreeningRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public CreateResult<ScreeningResponse> create(long viewerId, Role viewerRole, long patientId,
            ScreeningRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        requireValidDates(request);

        Optional<Screening> existing = LogRules.existing(repository, patientId, request.clientUuid());
        if (existing.isPresent()) {
            return CreateResult.existing(ScreeningResponse.from(existing.get()));
        }

        Screening screening = new Screening(patientId, request.clientUuid(), ClinicalSource.forRole(viewerRole),
                viewerId);
        apply(screening, request);
        Screening saved = LogRules.saveNew(repository, screening);
        access.recordCreate(viewerId, patientId, PatientDataType.SCREENINGS, saved.getId());
        return CreateResult.created(ScreeningResponse.from(saved));
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<ScreeningResponse> list(long viewerId, long patientId, ScreeningType screeningType,
            Instant from, Instant to, int page, int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        LogRules.Window window = LogRules.window(from, to, page, size, clock, LogRules.CLINICAL_RANGE);
        // performed_on is a date: the window [from, to) of instants becomes the UTC dates from its first to its last
        // instant, both inclusive (a "to" at exactly midnight does not include that day).
        LocalDate fromDate = window.from().atZone(ZoneOffset.UTC).toLocalDate();
        LocalDate toDate = window.to().minusNanos(1).atZone(ZoneOffset.UTC).toLocalDate();
        return PageResponse.from(repository.findInRange(patientId, screeningType, fromDate, toDate,
                window.pageable()), ScreeningResponse::from);
    }

    // Not @Transactional, like list().
    public ScreeningResponse get(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return ScreeningResponse.from(find(patientId, id));
    }

    @Transactional
    public ScreeningResponse update(long viewerId, long patientId, long id, ScreeningRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        Screening screening = find(patientId, id);
        access.checkCanChange(viewerId, patientId, screening.getEnteredBy(), false);
        requireValidDates(request);
        apply(screening, request);
        // Flush now so the new updated_at (set by a database trigger) is read back into the response.
        Screening saved = repository.saveAndFlush(screening);
        access.recordChange(viewerId, patientId, PatientDataType.SCREENINGS, id, HealthLogChange.HEALTH_LOG_UPDATED);
        return ScreeningResponse.from(saved);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        Screening screening = find(patientId, id);
        access.checkCanChange(viewerId, patientId, screening.getEnteredBy(), true);
        screening.markDeleted(clock.instant()); // soft delete: an UPDATE on commit, the row stays
        access.recordChange(viewerId, patientId, PatientDataType.SCREENINGS, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private Screening find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    /** performedOn: 1900 or later and not after today; nextDueOn: not before performedOn (ck_screenings_due). */
    private void requireValidDates(ScreeningRequest r) {
        if (r.performedOn().isBefore(EARLIEST)) {
            throw new InvalidFieldException("performedOn", "Date must not be before the year 1900");
        }
        if (r.performedOn().isAfter(LocalDate.ofInstant(clock.instant(), ZoneOffset.UTC))) {
            throw new InvalidFieldException("performedOn", "Date must not be in the future");
        }
        if (r.nextDueOn() != null && r.nextDueOn().isBefore(r.performedOn())) {
            throw new InvalidFieldException("nextDueOn", "Next due date must not be before the performed date");
        }
    }

    private static void apply(Screening screening, ScreeningRequest r) {
        screening.update(r.screeningType(), r.performedOn(), r.result(), LogRules.text(r.findings()), r.nextDueOn(),
                LogRules.text(r.performedByName()), LogRules.text(r.notes()));
    }
}
