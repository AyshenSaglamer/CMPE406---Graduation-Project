package com.diamate.backend.service;

import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.ConditionRequest;
import com.diamate.backend.api.dto.response.ConditionResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.ConditionStatus;
import com.diamate.backend.entity.PatientCondition;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientConditionRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Conditions (comorbidities, allergies, family history) of one patient. Same pattern as the screenings: clinical write
 * access, the ownership rule for changes (HealthDataAccess.checkCanChange), the server-chosen source (CLINICIAN for a
 * clinician, otherwise MANUAL). There is no time window: the list is newest first and can be filtered by status.
 */
@Service
public class ConditionService {

    private static final String NOT_FOUND = "Condition not found";
    private static final LocalDate EARLIEST = LocalDate.of(1900, 1, 1);

    private final PatientConditionRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public ConditionService(PatientConditionRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public CreateResult<ConditionResponse> create(long viewerId, Role viewerRole, long patientId,
            ConditionRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        requireValidDates(request);

        Optional<PatientCondition> existing = LogRules.existing(repository, patientId, request.clientUuid());
        if (existing.isPresent()) {
            return CreateResult.existing(ConditionResponse.from(existing.get()));
        }

        PatientCondition condition = new PatientCondition(patientId, request.clientUuid(),
                ClinicalSource.forRole(viewerRole), viewerId);
        apply(condition, request);
        PatientCondition saved = LogRules.saveNew(repository, condition);
        access.recordCreate(viewerId, patientId, PatientDataType.CONDITIONS, saved.getId());
        return CreateResult.created(ConditionResponse.from(saved));
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<ConditionResponse> list(long viewerId, long patientId, ConditionStatus status, int page,
            int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return PageResponse.from(repository.findByStatus(patientId, status, LogRules.page(page, size)),
                ConditionResponse::from);
    }

    // Not @Transactional, like list().
    public ConditionResponse get(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return ConditionResponse.from(find(patientId, id));
    }

    @Transactional
    public ConditionResponse update(long viewerId, long patientId, long id, ConditionRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        PatientCondition condition = find(patientId, id);
        access.checkCanChange(viewerId, patientId, condition.getEnteredBy(), false);
        requireValidDates(request);
        apply(condition, request);
        // Flush now so the new updated_at (set by a database trigger) is read back into the response.
        PatientCondition saved = repository.saveAndFlush(condition);
        access.recordChange(viewerId, patientId, PatientDataType.CONDITIONS, id, HealthLogChange.HEALTH_LOG_UPDATED);
        return ConditionResponse.from(saved);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        PatientCondition condition = find(patientId, id);
        access.checkCanChange(viewerId, patientId, condition.getEnteredBy(), true);
        condition.markDeleted(clock.instant()); // soft delete: an UPDATE on commit, the row stays
        access.recordChange(viewerId, patientId, PatientDataType.CONDITIONS, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private PatientCondition find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    /** sinceDate: 1900 or later and not after today. */
    private void requireValidDates(ConditionRequest r) {
        if (r.sinceDate() != null && r.sinceDate().isBefore(EARLIEST)) {
            throw new InvalidFieldException("sinceDate", "Date must not be before the year 1900");
        }
        if (r.sinceDate() != null && r.sinceDate().isAfter(LocalDate.ofInstant(clock.instant(), ZoneOffset.UTC))) {
            throw new InvalidFieldException("sinceDate", "Date must not be in the future");
        }
    }

    private static void apply(PatientCondition condition, ConditionRequest r) {
        condition.update(r.kind(), r.conditionCode(), LogRules.text(r.name()),
                r.status() == null ? ConditionStatus.ACTIVE : r.status(), r.sinceDate(), LogRules.text(r.notes()));
    }
}
