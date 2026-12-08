package com.diamate.backend.service;

import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneOffset;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.TreatmentPlanRequest;
import com.diamate.backend.api.dto.response.TreatmentPlanResponse;
import com.diamate.backend.entity.TreatmentPlan;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.TreatmentPlanRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * The treatment plan of one patient. Only a clinician with clinical write access sets a plan (the controller checks
 * the role). A plan is never edited: setting a new one closes the active plans (end date today) and opens a new one
 * starting today, in one transaction. Dates are calendar dates in UTC.
 */
@Service
public class TreatmentPlanService {

    private final TreatmentPlanRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public TreatmentPlanService(TreatmentPlanRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public TreatmentPlanResponse getActive(long viewerId, long patientId) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return repository.findFirstByPatientIdAndActiveTrueOrderByStartDateDescIdDesc(patientId)
                .map(TreatmentPlanResponse::from)
                .orElseThrow(() -> new ResourceNotFoundException("No active plan"));
    }

    @Transactional
    public TreatmentPlanResponse replace(long viewerId, long patientId, TreatmentPlanRequest request) {
        access.checkCanWriteClinical(viewerId, patientId);
        if (request.targetGlucoseMin() != null && request.targetGlucoseMax() != null
                && request.targetGlucoseMin() >= request.targetGlucoseMax()) {
            throw new InvalidFieldException("targetGlucoseMin", "Minimum must be below the maximum");
        }

        // One PUT per patient at a time: without the lock two concurrent PUTs can each insert an active plan.
        repository.lockPatientPlans("treatment-plan:" + patientId);
        LocalDate today = LocalDate.ofInstant(clock.instant(), ZoneOffset.UTC);
        repository.closeActivePlans(patientId, today);

        TreatmentPlan plan = new TreatmentPlan(patientId, viewerId, today);
        plan.setDetails(request.targetGlucoseMin(), request.targetGlucoseMax(), request.targetHba1cPct(),
                request.carbRatioGPerUnit(), request.correctionFactorMgdlPerUnit(), request.basalUnitsPerDay(),
                LogRules.text(request.prescribedInsulin()), LogRules.text(request.notes()));
        // Flush now so the created_at / updated_at set by the database are read back into the response.
        TreatmentPlan saved = repository.saveAndFlush(plan);
        access.recordChange(viewerId, patientId, PatientDataType.TREATMENT_PLANS, saved.getId(),
                HealthLogChange.HEALTH_LOG_UPDATED);
        return TreatmentPlanResponse.from(saved);
    }
}
