package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.time.Instant;

/** Newest result of one test type (v_latest_lab_results). outOfTarget is null when there is no target or the unit differs. */
public record LatestLabResponse(String testType, String displayNameTr, BigDecimal value, String unit, Instant takenAt,
        BigDecimal targetMin, BigDecimal targetMax, Boolean outOfTarget) {
}
