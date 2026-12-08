package com.diamate.backend.service;

import java.time.Clock;
import java.time.Instant;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.LabResultRequest;
import com.diamate.backend.api.dto.response.LabResultResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.LabResult;
import com.diamate.backend.entity.LabSource;
import com.diamate.backend.entity.LabTestType;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.LabResultRepository;
import com.diamate.backend.repository.LabTestTypeRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Lab results of one patient. The pattern of the other clinical resources: clinical write access (the patient, or a
 * clinician / caregiver with clinical_write), the ownership rule for changes (HealthDataAccess.checkCanChange), the
 * server-chosen source, then the rules and the repository.
 */
@Service
public class LabResultService {

    private static final String NOT_FOUND = "Lab result not found";

    private final LabResultRepository repository;
    private final LabTestTypeRepository testTypes;
    private final HealthDataAccess access;
    private final Clock clock;

    public LabResultService(LabResultRepository repository, LabTestTypeRepository testTypes, HealthDataAccess access,
            Clock clock) {
        this.repository = repository;
        this.testTypes = testTypes;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public CreateResult<LabResultResponse> create(long viewerId, Role viewerRole, long patientId,
            LabResultRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        LogRules.requireLogTime(request.takenAt(), "takenAt", clock);
        String unit = resolveUnit(request);

        Optional<LabResult> existing = LogRules.existing(repository, patientId, request.clientUuid());
        if (existing.isPresent()) {
            return CreateResult.existing(LabResultResponse.from(existing.get()));
        }

        LabResult result = new LabResult(patientId, request.clientUuid(),
                LabSource.from(ClinicalSource.forRole(viewerRole)), viewerId);
        apply(result, request, unit);
        LabResult saved = LogRules.saveNew(repository, result);
        access.recordCreate(viewerId, patientId, PatientDataType.LAB_RESULTS, saved.getId());
        return CreateResult.created(LabResultResponse.from(saved));
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<LabResultResponse> list(long viewerId, long patientId, String testType, Instant from,
            Instant to, int page, int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        LogRules.Window window = LogRules.window(from, to, page, size, clock, LogRules.CLINICAL_RANGE);
        return PageResponse.from(
                repository.findInRange(patientId, LogRules.text(testType), window.from(), window.to(),
                        window.pageable()),
                LabResultResponse::from);
    }

    // Not @Transactional, like list().
    public LabResultResponse get(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return LabResultResponse.from(find(patientId, id));
    }

    @Transactional
    public LabResultResponse update(long viewerId, long patientId, long id, LabResultRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        LabResult result = find(patientId, id);
        access.checkCanChange(viewerId, patientId, result.getEnteredBy(), false);
        LogRules.requireLogTime(request.takenAt(), "takenAt", clock);
        apply(result, request, resolveUnit(request));
        // Flush now so the new updated_at (set by a database trigger) is read back into the response.
        LabResult saved = repository.saveAndFlush(result);
        access.recordChange(viewerId, patientId, PatientDataType.LAB_RESULTS, id, HealthLogChange.HEALTH_LOG_UPDATED);
        return LabResultResponse.from(saved);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        LabResult result = find(patientId, id);
        access.checkCanChange(viewerId, patientId, result.getEnteredBy(), true);
        result.markDeleted(clock.instant()); // soft delete: an UPDATE on commit, the row stays
        access.recordChange(viewerId, patientId, PatientDataType.LAB_RESULTS, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private LabResult find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    /** The unit to store: the catalogue's unit when none is sent, otherwise the sent unit must be the catalogue's. */
    private String resolveUnit(LabResultRequest request) {
        LabTestType type = testTypes.findById(request.testType().trim())
                .orElseThrow(() -> new InvalidFieldException("testType", "Unknown lab test type"));
        String unit = LogRules.text(request.unit());
        if (unit == null) {
            return type.getDefaultUnit();
        }
        if (!unit.equals(type.getDefaultUnit())) {
            throw new InvalidFieldException("unit", "Unit for " + type.getCode() + " must be " + type.getDefaultUnit());
        }
        return unit;
    }

    private static void apply(LabResult result, LabResultRequest request, String unit) {
        result.update(request.testType().trim(), request.value(), unit, request.takenAt(),
                LogRules.text(request.notes()));
    }
}
