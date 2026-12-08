package com.diamate.backend.service;

import java.util.Arrays;
import java.util.EnumSet;
import java.util.Set;

import org.springframework.stereotype.Component;

import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;

/**
 * Who may read or write a patient's health data. Kept in one place so every data type follows the same rule
 * (and so the write rule can be widened later, e.g. for caregivers, without touching every service).
 *
 * Both checks answer 404 "Patient not found" when access is missing, like the overview endpoint: the
 * response must not reveal whether a patient id exists.
 */
@Component
public class HealthDataAccess {

    private final PatientAccessRepository patientAccessRepository;
    private final AuditService auditService;

    public HealthDataAccess(PatientAccessRepository patientAccessRepository, AuditService auditService) {
        this.patientAccessRepository = patientAccessRepository;
        this.auditService = auditService;
    }

    /**
     * The patient, or a clinician / caregiver with an ACTIVE relationship that grants the permission of this data
     * type (fn_can_access). A read by anyone other than the patient is written to the audit log, allowed or not.
     *
     * The audit row is written in its own transaction, so callers must not be inside a read-only transaction:
     * the services' read methods are therefore not @Transactional (each repository call has its own).
     */
    public void checkCanRead(long viewerId, long patientId, PatientDataType data) {
        if (!canRead(viewerId, patientId, data)) {
            throw new ResourceNotFoundException("Patient not found");
        }
    }

    /** Same rule and audit row as checkCanRead, but answers instead of throwing. */
    public boolean canRead(long viewerId, long patientId, PatientDataType data) {
        boolean allowed = patientAccessRepository.canAccess(viewerId, patientId, data.permission());
        if (viewerId != patientId) {
            auditService.patientDataViewed(viewerId, patientId, data, allowed);
        }
        return allowed;
    }

    /**
     * For an optional part of a response that was already checked with checkCanRead (the meals and activities that
     * the AI analyses add when the viewer may see them): true if the viewer may see this data type. Only an included
     * part is a read, so only then is it audited (allowed). Leaving a part out writes nothing: the viewer did not ask
     * for it, and a refused-read row would show the patient an attempt that never happened (final checklist,
     * 25 November: each analysis by a doctor without the meal permission wrote two refused reads).
     */
    public boolean includeIfAllowed(long viewerId, long patientId, PatientDataType data) {
        boolean allowed = patientAccessRepository.canAccess(viewerId, patientId, data.permission());
        if (allowed && viewerId != patientId) {
            auditService.patientDataViewed(viewerId, patientId, data, true);
        }
        return allowed;
    }

    /**
     * Which of these data types the viewer may see, without an audit row. Only for deciding which FIELDS of a response
     * that was already checked and audited with checkCanRead are shown (the overview's therapy type and open-alert
     * count). Package-private on purpose: returning a data set must go through checkCanRead / canRead, so the read is
     * audited.
     */
    Set<PatientDataType> visibleFields(long viewerId, long patientId, PatientDataType... fields) {
        Set<String> granted = patientAccessRepository.grantedPermissions(viewerId, patientId,
                Arrays.stream(fields).map(PatientDataType::permission).toList());
        Set<PatientDataType> visible = EnumSet.noneOf(PatientDataType.class);
        for (PatientDataType field : fields) {
            if (granted.contains(field.permission())) {
                visible.add(field);
            }
        }
        return visible;
    }

    /**
     * Audit row for an allowed read whose access was already decided by fn_can_access inside the query itself (a
     * list over several patients, such as the care team summary). Package-private for the same reason as
     * visibleFields: other reads must go through checkCanRead / canRead.
     */
    void recordAllowedRead(long viewerId, long patientId, PatientDataType data) {
        if (viewerId != patientId) {
            auditService.patientDataViewed(viewerId, patientId, data, true);
        }
    }

    /**
     * Records that a log was corrected or deleted (who, whose, which log; not the values). Called by the log services
     * inside their transaction, so the audit row and the change are committed together.
     */
    public void recordChange(long viewerId, long patientId, PatientDataType data, long logId,
            AuditService.HealthLogChange change) {
        auditService.healthLogChanged(viewerId, patientId, data, logId, change);
    }

    /**
     * The patient, or the caregiver who manages this patient (a dependent without an account, V12): fn_can_access with
     * the 'write' permission. Nobody else writes, not even a clinician or caregiver with every view permission.
     * The log controllers allow the PATIENT and CAREGIVER roles; a clinician gets 403 before reaching this check.
     */
    public void checkCanWrite(long viewerId, long patientId) {
        if (viewerId != patientId && !patientAccessRepository.canAccess(viewerId, patientId, WRITE)) {
            throw new ResourceNotFoundException("Patient not found");
        }
    }

    /**
     * Who may enter clinical data (labs, vitals, notes, ...): the patient, or a clinician / caregiver whose ACTIVE
     * relationship grants 'clinical_write' (fn_can_access, V14). Same 404 as the other checks. A clinician or caregiver
     * writing to their own id is "the patient" by id but has no patient profile (the foreign key of every clinical
     * table), so that is a 404 too, not a database error.
     */
    public void checkCanWriteClinical(long viewerId, long patientId) {
        boolean allowed = viewerId == patientId
                ? patientAccessRepository.hasPatientProfile(patientId)
                : patientAccessRepository.canAccess(viewerId, patientId, CLINICAL_WRITE);
        if (!allowed) {
            throw new ResourceNotFoundException("Patient not found");
        }
    }

    /**
     * Only the person who entered a clinical record may change it (call after checkCanWriteClinical). A record with
     * no author (the author's account was deleted) belongs to the patient. A patient may also delete, not edit, a
     * record whose author no longer has clinical write access (e.g. the care relationship ended).
     */
    public void checkCanChange(long viewerId, long patientId, Long authorId, boolean deleting) {
        boolean allowed;
        if (authorId != null) {
            allowed = authorId == viewerId
                    || (deleting && viewerId == patientId
                            && !patientAccessRepository.canAccess(authorId, patientId, CLINICAL_WRITE));
        } else {
            allowed = viewerId == patientId;
        }
        if (!allowed) {
            throw new NotRecordOwnerException();
        }
    }

    /** Records that someone other than the patient created a record (the patient's own entries are not audited). */
    public void recordCreate(long viewerId, long patientId, PatientDataType data, long recordId) {
        if (viewerId != patientId) {
            auditService.healthLogChanged(viewerId, patientId, data, recordId,
                    AuditService.HealthLogChange.HEALTH_LOG_CREATED);
        }
    }

    /** fn_can_access permission of clinicians and caregivers who may enter clinical data. */
    static final String CLINICAL_WRITE = "clinical_write";

    /** fn_can_access permission of the managing caregiver (and of the patient themself). */
    static final String WRITE = "write";
}
