package com.diamate.backend.service;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.Set;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.response.CareTeamPatientResponse;
import com.diamate.backend.api.dto.response.CareTeamPatientSummaryResponse;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.api.dto.response.PatientOverviewResponse;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;

@Service
public class PatientService {

    private final PatientAccessRepository patientAccessRepository;
    private final HealthDataAccess access;
    private final Clock clock;

    public PatientService(PatientAccessRepository patientAccessRepository, HealthDataAccess access, Clock clock) {
        this.patientAccessRepository = patientAccessRepository;
        this.access = access;
        this.clock = clock;
    }

    /**
     * Object-level authorization: the role check alone is not enough, because any clinician could otherwise
     * read any patient by changing the id in the URL. "No access" and "no such patient" both return 404,
     * so the response does not reveal which patient ids exist.
     * Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
     *
     * The overview is shared with the "glucose" permission. Its other fields follow their own permission: the
     * therapy type is medication data ("medications") and the open-alert count is alert data ("alerts"); without
     * that permission they are null.
     */
    public PatientOverviewResponse getOverview(long viewerId, long patientId) {
        access.checkCanRead(viewerId, patientId, PatientDataType.OVERVIEW);
        PatientOverviewResponse overview = patientAccessRepository.findOverview(patientId)
                .map(PatientOverviewResponse::from)
                .orElseThrow(() -> new ResourceNotFoundException("Patient not found"));
        Set<PatientDataType> visible = access.visibleFields(viewerId, patientId, PatientDataType.INSULIN_LOGS,
                PatientDataType.ALERTS);
        return overview.limitedTo(visible.contains(PatientDataType.INSULIN_LOGS),
                visible.contains(PatientDataType.ALERTS));
    }

    /** Patients of a clinician or caregiver (role enforced in CareTeamController). */
    @Transactional(readOnly = true)
    public List<CareTeamPatientResponse> getCareTeamPatients(long memberId) {
        return patientAccessRepository.findActivePatientsOf(memberId).stream()
                .map(CareTeamPatientResponse::from)
                .toList();
    }

    public static final int SUMMARY_DEFAULT_DAYS = 14;
    static final int SUMMARY_MAX_DAYS = 90;

    /**
     * The doctor panel's patient list: every patient of the member with the latest glucose, the glucose statistics of
     * the last [days] days and the open alert count, each only with its permission (see
     * CareTeamPatientSummaryResponse). Patients who need attention first (most open alerts, then lowest time in
     * range), then by name.
     *
     * Every patient whose glucose data is shown gets an audit row, like a read of their overview. Not
     * @Transactional, for the same reason as getOverview.
     */
    public List<CareTeamPatientSummaryResponse> getCareTeamSummaries(long memberId, int days) {
        if (days < 1 || days > SUMMARY_MAX_DAYS) {
            throw new InvalidFieldException("days", "days must be between 1 and " + SUMMARY_MAX_DAYS);
        }
        Instant to = clock.instant();
        Instant from = to.minus(Duration.ofDays(days));
        List<CareTeamPatientSummaryResponse> summaries = patientAccessRepository
                .findCareTeamSummaries(memberId, from, to).stream()
                .map(CareTeamPatientSummaryResponse::from)
                .sorted(ATTENTION_FIRST)
                .toList();
        summaries.stream()
                .filter(CareTeamPatientSummaryResponse::canViewGlucose)
                .forEach(s -> access.recordAllowedRead(memberId, s.patientId(), PatientDataType.OVERVIEW));
        return summaries;
    }

    private static final Comparator<CareTeamPatientSummaryResponse> ATTENTION_FIRST = Comparator
            .comparing(CareTeamPatientSummaryResponse::needsAttention).reversed()
            .thenComparing(s -> s.openAlerts() == null ? 0 : s.openAlerts(), Comparator.reverseOrder())
            .thenComparing(CareTeamPatientSummaryResponse::timeInRangePct,
                    Comparator.nullsLast(Comparator.naturalOrder()))
            .thenComparing(CareTeamPatientSummaryResponse::lastName, String.CASE_INSENSITIVE_ORDER)
            .thenComparing(CareTeamPatientSummaryResponse::firstName, String.CASE_INSENSITIVE_ORDER)
            .thenComparingLong(CareTeamPatientSummaryResponse::patientId);
}
