package com.diamate.backend.api.dto.response;

import java.time.Instant;

import com.diamate.backend.repository.PatientAccessRepository.CareTeamSummaryRow;

/**
 * A row of the doctor panel's patient list (GET /api/v1/care-team/patients/summary). Glucose values in mg/dL, the
 * statistics over the requested period (default 14 days) against the patient's own target range.
 *
 * Without the "glucose" permission lastGlucose*, readings, meanMgdl and the three percentages are null; without the
 * "alerts" permission openAlerts is null (canViewGlucose / canReceiveAlerts say which). The percentages are also null
 * when there is no reading in the period.
 *
 * needsAttention: open alerts, or the international CGM consensus targets are missed (time in range below 70 %, time
 * below range 4 % or more, time above range more than 25 %). The list puts these patients first.
 */
public record CareTeamPatientSummaryResponse(long patientId, String firstName, String lastName, boolean managed,
        String diabetesType, int targetMinMgdl, int targetMaxMgdl, boolean canViewGlucose, boolean canReceiveAlerts,
        Integer lastGlucoseMgdl, Instant lastGlucoseAt, Long readings, Double meanMgdl, Double timeInRangePct,
        Double timeBelowRangePct, Double timeAboveRangePct, Long openAlerts, boolean needsAttention) {

    static final double TIR_TARGET_PCT = 70;
    static final double TBR_LIMIT_PCT = 4;
    static final double TAR_LIMIT_PCT = 25;

    public static CareTeamPatientSummaryResponse from(CareTeamSummaryRow row) {
        return new CareTeamPatientSummaryResponse(row.patientId(), row.firstName(), row.lastName(), row.managed(),
                row.diabetesType(), row.targetMinMgdl(), row.targetMaxMgdl(), row.canViewGlucose(),
                row.canReceiveAlerts(), row.lastGlucoseMgdl(), row.lastGlucoseAt(), row.readings(), row.meanMgdl(),
                row.timeInRangePct(), row.timeBelowRangePct(), row.timeAboveRangePct(), row.openAlerts(),
                needsAttention(row));
    }

    private static boolean needsAttention(CareTeamSummaryRow row) {
        if (row.openAlerts() != null && row.openAlerts() > 0) {
            return true;
        }
        return (row.timeInRangePct() != null && row.timeInRangePct() < TIR_TARGET_PCT)
                || (row.timeBelowRangePct() != null && row.timeBelowRangePct() >= TBR_LIMIT_PCT)
                || (row.timeAboveRangePct() != null && row.timeAboveRangePct() > TAR_LIMIT_PCT);
    }
}
