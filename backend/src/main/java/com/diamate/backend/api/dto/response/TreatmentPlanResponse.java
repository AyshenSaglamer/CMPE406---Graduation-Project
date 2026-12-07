package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

import com.diamate.backend.entity.TreatmentPlan;

/** clinicianId is null when the clinician's account was deleted. */
public record TreatmentPlanResponse(long id, Long clinicianId, Integer targetGlucoseMin, Integer targetGlucoseMax,
        BigDecimal targetHba1cPct, BigDecimal carbRatioGPerUnit, BigDecimal correctionFactorMgdlPerUnit,
        BigDecimal basalUnitsPerDay, String prescribedInsulin, String notes, LocalDate startDate, LocalDate endDate,
        boolean isActive, Instant createdAt, Instant updatedAt) {

    public static TreatmentPlanResponse from(TreatmentPlan p) {
        return new TreatmentPlanResponse(p.getId(), p.getClinicianId(), p.getTargetGlucoseMin(),
                p.getTargetGlucoseMax(), p.getTargetHba1cPct(), p.getCarbRatioGPerUnit(),
                p.getCorrectionFactorMgdlPerUnit(), p.getBasalUnitsPerDay(), p.getPrescribedInsulin(), p.getNotes(),
                p.getStartDate(), p.getEndDate(), p.isActive(), p.getCreatedAt(), p.getUpdatedAt());
    }
}
