package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

/** One row of v_patient_clinical_summary (without patient_id). Values without data are null. */
public record ClinicalSummaryResponse(Integer lastSystolicMmhg, Integer lastDiastolicMmhg, Instant lastBpAt,
        BigDecimal lastWeightKg, Instant lastWeightAt, BigDecimal bmi, Integer overdueScreenings,
        Instant lastSeriousEventAt, String lastSeriousEventType, Integer activeConditions, LocalDate nextVisitDate) {
}
