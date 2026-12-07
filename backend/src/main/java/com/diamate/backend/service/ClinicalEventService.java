package com.diamate.backend.service;

import java.time.Clock;
import java.time.Instant;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.ClinicalEventRequest;
import com.diamate.backend.api.dto.response.ClinicalEventResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.ClinicalEvent;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ClinicalEventRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Serious clinical events of one patient. Same pattern as the lab results and vital signs: clinical write access, the
 * ownership rule for changes (HealthDataAccess.checkCanChange), the server-chosen source (CLINICIAN for a clinician,
 * otherwise MANUAL), then the rules.
 */
@Service
public class ClinicalEventService {

    private static final String NOT_FOUND = "Clinical event not found";

    private final ClinicalEventRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public ClinicalEventService(ClinicalEventRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public CreateResult<ClinicalEventResponse> create(long viewerId, Role viewerRole, long patientId,
            ClinicalEventRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        requireValidTimes(request);

        Optional<ClinicalEvent> existing = LogRules.existing(repository, patientId, request.clientUuid());
        if (existing.isPresent()) {
            return CreateResult.existing(ClinicalEventResponse.from(existing.get()));
        }

        ClinicalEvent event = new ClinicalEvent(patientId, request.clientUuid(), ClinicalSource.forRole(viewerRole),
                viewerId);
        apply(event, request);
        ClinicalEvent saved = LogRules.saveNew(repository, event);
        access.recordCreate(viewerId, patientId, PatientDataType.CLINICAL_EVENTS, saved.getId());
        return CreateResult.created(ClinicalEventResponse.from(saved));
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<ClinicalEventResponse> list(long viewerId, long patientId, Instant from, Instant to, int page,
            int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        LogRules.Window window = LogRules.window(from, to, page, size, clock, LogRules.CLINICAL_RANGE);
        return PageResponse.from(repository.findInRange(patientId, window.from(), window.to(), window.pageable()),
                ClinicalEventResponse::from);
    }

    // Not @Transactional, like list().
    public ClinicalEventResponse get(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return ClinicalEventResponse.from(find(patientId, id));
    }

    @Transactional
    public ClinicalEventResponse update(long viewerId, long patientId, long id, ClinicalEventRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        ClinicalEvent event = find(patientId, id);
        access.checkCanChange(viewerId, patientId, event.getEnteredBy(), false);
        requireValidTimes(request);
        apply(event, request);
        // Flush now so the new updated_at (set by a database trigger) is read back into the response.
        ClinicalEvent saved = repository.saveAndFlush(event);
        access.recordChange(viewerId, patientId, PatientDataType.CLINICAL_EVENTS, id, HealthLogChange.HEALTH_LOG_UPDATED);
        return ClinicalEventResponse.from(saved);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        ClinicalEvent event = find(patientId, id);
        access.checkCanChange(viewerId, patientId, event.getEnteredBy(), true);
        event.markDeleted(clock.instant()); // soft delete: an UPDATE on commit, the row stays
        access.recordChange(viewerId, patientId, PatientDataType.CLINICAL_EVENTS, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private ClinicalEvent find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    /** occurredAt: a valid log time (not in the future); endedAt: not before occurredAt (ck_clinical_events_end). */
    private void requireValidTimes(ClinicalEventRequest r) {
        LogRules.requireLogTime(r.occurredAt(), "occurredAt", clock);
        if (r.endedAt() != null && r.endedAt().isBefore(r.occurredAt())) {
            throw new InvalidFieldException("endedAt", "End time must not be before the start time");
        }
    }

    private static void apply(ClinicalEvent event, ClinicalEventRequest r) {
        event.update(r.eventType(), r.occurredAt(), r.endedAt(), r.requiredAssistance(), r.glucoseValueMgdl(),
                LogRules.text(r.hospitalName()), LogRules.text(r.notes()));
    }
}
