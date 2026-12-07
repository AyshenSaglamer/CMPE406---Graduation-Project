package com.diamate.backend.service;

import java.time.Clock;
import java.time.Instant;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.VitalSignRequest;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.VitalSignResponse;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.VitalSign;
import com.diamate.backend.entity.VitalSource;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.VitalSignRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Vital signs of one patient. Same pattern as the lab results: clinical write access, the ownership rule for changes
 * (HealthDataAccess.checkCanChange), the server-chosen source (DEVICE when the app says so), then the rules.
 */
@Service
public class VitalSignService {

    private static final String NOT_FOUND = "Vital sign not found";

    private final VitalSignRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public VitalSignService(VitalSignRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public CreateResult<VitalSignResponse> create(long viewerId, Role viewerRole, long patientId,
            VitalSignRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        LogRules.requireLogTime(request.measuredAt(), "measuredAt", clock);
        requireValidMeasurements(request);

        Optional<VitalSign> existing = LogRules.existing(repository, patientId, request.clientUuid());
        if (existing.isPresent()) {
            return CreateResult.existing(VitalSignResponse.from(existing.get()));
        }

        VitalSource source = Boolean.TRUE.equals(request.fromDevice()) ? VitalSource.DEVICE
                : VitalSource.from(ClinicalSource.forRole(viewerRole));
        VitalSign vital = new VitalSign(patientId, request.clientUuid(), source, viewerId);
        apply(vital, request);
        VitalSign saved = LogRules.saveNew(repository, vital);
        access.recordCreate(viewerId, patientId, PatientDataType.VITAL_SIGNS, saved.getId());
        return CreateResult.created(VitalSignResponse.from(saved));
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<VitalSignResponse> list(long viewerId, long patientId, Instant from, Instant to, int page,
            int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        LogRules.Window window = LogRules.window(from, to, page, size, clock, LogRules.CLINICAL_RANGE);
        return PageResponse.from(repository.findInRange(patientId, window.from(), window.to(), window.pageable()),
                VitalSignResponse::from);
    }

    // Not @Transactional, like list().
    public VitalSignResponse get(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return VitalSignResponse.from(find(patientId, id));
    }

    @Transactional
    public VitalSignResponse update(long viewerId, long patientId, long id, VitalSignRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        VitalSign vital = find(patientId, id);
        access.checkCanChange(viewerId, patientId, vital.getEnteredBy(), false);
        LogRules.requireLogTime(request.measuredAt(), "measuredAt", clock);
        requireValidMeasurements(request);
        apply(vital, request);
        // Flush now so the new updated_at (set by a database trigger) is read back into the response.
        VitalSign saved = repository.saveAndFlush(vital);
        access.recordChange(viewerId, patientId, PatientDataType.VITAL_SIGNS, id, HealthLogChange.HEALTH_LOG_UPDATED);
        return VitalSignResponse.from(saved);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        VitalSign vital = find(patientId, id);
        access.checkCanChange(viewerId, patientId, vital.getEnteredBy(), true);
        vital.markDeleted(clock.instant()); // soft delete: an UPDATE on commit, the row stays
        access.recordChange(viewerId, patientId, PatientDataType.VITAL_SIGNS, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private VitalSign find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    /** The same rules as ck_vitals_any, ck_vitals_bp_pair and ck_vitals_bp_order, as 400 instead of a database error. */
    private static void requireValidMeasurements(VitalSignRequest r) {
        if (r.systolicMmhg() == null && r.diastolicMmhg() == null && r.heartRateBpm() == null
                && r.weightKg() == null && r.waistCm() == null) {
            throw new InvalidFieldException("systolicMmhg", "At least one measurement is required");
        }
        if (r.systolicMmhg() != null && r.diastolicMmhg() == null) {
            throw new InvalidFieldException("diastolicMmhg", "Diastolic pressure is required with systolic pressure");
        }
        if (r.systolicMmhg() == null && r.diastolicMmhg() != null) {
            throw new InvalidFieldException("systolicMmhg", "Systolic pressure is required with diastolic pressure");
        }
        if (r.systolicMmhg() != null && r.systolicMmhg() <= r.diastolicMmhg()) {
            throw new InvalidFieldException("systolicMmhg", "Systolic pressure must be higher than diastolic pressure");
        }
    }

    private static void apply(VitalSign vital, VitalSignRequest r) {
        vital.update(r.measuredAt(), r.systolicMmhg(), r.diastolicMmhg(), r.heartRateBpm(), r.weightKg(),
                r.waistCm(), LogRules.text(r.notes()));
    }
}
