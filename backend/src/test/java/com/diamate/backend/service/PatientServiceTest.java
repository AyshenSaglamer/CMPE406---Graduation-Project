package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.Set;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.diamate.backend.api.dto.response.CareTeamPatientResponse;
import com.diamate.backend.api.dto.response.CareTeamPatientSummaryResponse;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.api.dto.response.PatientOverviewResponse;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.PatientAccessRepository.CareTeamPatientRow;
import com.diamate.backend.repository.PatientAccessRepository.CareTeamSummaryRow;
import com.diamate.backend.repository.PatientAccessRepository.PatientOverviewRow;

/** Data-level authorization. The access rule itself (fn_can_access) is checked against the real database with Postman. */
@ExtendWith(MockitoExtension.class)
class PatientServiceTest {

    private static final long CLINICIAN = 2;
    private static final long PATIENT = 5;
    private static final Instant NOW = Instant.parse("2026-12-04T10:00:00Z");

    @Mock
    private PatientAccessRepository repository;

    @Mock
    private AuditService auditService;

    private PatientService service;

    @BeforeEach
    void setUp() {
        service = new PatientService(repository, new HealthDataAccess(repository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @Test
    void overviewIsReturnedWhenAccessIsGranted() {
        when(repository.canAccess(CLINICIAN, PATIENT, "glucose")).thenReturn(true);
        when(repository.findOverview(PATIENT)).thenReturn(Optional.of(new PatientOverviewRow(
                PATIENT, "Demo Patient", "01", "MALE", 34, "TYPE_1", "PUMP", 70, 180, 96, Instant.now(), 1)));

        PatientOverviewResponse overview = service.getOverview(CLINICIAN, PATIENT);

        assertThat(overview.patientId()).isEqualTo(PATIENT);
        assertThat(overview.lastGlucoseMgdl()).isEqualTo(96);
        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.OVERVIEW, true);
    }

    @Test
    void overviewLeavesOutTherapyTypeAndOpenAlertsWithoutTheirPermissions() {
        // Glucose only: the therapy type is medication data, the alert count is alert data.
        when(repository.canAccess(CLINICIAN, PATIENT, "glucose")).thenReturn(true);
        when(repository.findOverview(PATIENT)).thenReturn(Optional.of(new PatientOverviewRow(
                PATIENT, "Demo Patient", "01", "MALE", 34, "TYPE_1", "PUMP", 70, 180, 96, Instant.now(), 3)));

        PatientOverviewResponse overview = service.getOverview(CLINICIAN, PATIENT);

        assertThat(overview.therapyType()).isNull();
        assertThat(overview.openAlerts()).isNull();
        assertThat(overview.lastGlucoseMgdl()).isEqualTo(96);
        // Only the overview read is audited, not the two field checks.
        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.OVERVIEW, true);
        verifyNoMoreInteractions(auditService);
    }

    @Test
    void overviewShowsTherapyTypeAndOpenAlertsWithTheirPermissions() {
        when(repository.canAccess(CLINICIAN, PATIENT, "glucose")).thenReturn(true);
        when(repository.grantedPermissions(CLINICIAN, PATIENT, List.of("medications", "alerts")))
                .thenReturn(Set.of("medications", "alerts"));
        when(repository.findOverview(PATIENT)).thenReturn(Optional.of(new PatientOverviewRow(
                PATIENT, "Demo Patient", "01", "MALE", 34, "TYPE_1", "PUMP", 70, 180, 96, Instant.now(), 3)));

        PatientOverviewResponse overview = service.getOverview(CLINICIAN, PATIENT);

        assertThat(overview.therapyType()).isEqualTo("PUMP");
        assertThat(overview.openAlerts()).isEqualTo(3L);
    }

    @Test
    void noAccessIs404AndThePatientDataIsNeverRead() {
        when(repository.canAccess(CLINICIAN, PATIENT, "glucose")).thenReturn(false);

        assertThatThrownBy(() -> service.getOverview(CLINICIAN, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found");
        verify(repository, never()).findOverview(anyLong());
        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.OVERVIEW, false);
    }

    @Test
    void accessButNoPatientProfileIsAlso404() {
        when(repository.canAccess(PATIENT, PATIENT, "glucose")).thenReturn(true);
        when(repository.findOverview(PATIENT)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.getOverview(PATIENT, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found");
        verifyNoInteractions(auditService); // own data: not audited
    }

    @Test
    void careTeamListMapsRows() {
        when(repository.findActivePatientsOf(CLINICIAN)).thenReturn(List.of(
                new CareTeamPatientRow(PATIENT, "Demo Patient", "01", true, true, true, true, true, true, true, false)));

        List<CareTeamPatientResponse> patients = service.getCareTeamPatients(CLINICIAN);

        assertThat(patients).extracting(CareTeamPatientResponse::patientId).containsExactly(PATIENT);
    }

    // ---------- care team summary (doctor panel patient list) ----------

    @Test
    void summaryReadsTheLastDaysUpToNow() {
        when(repository.findCareTeamSummaries(CLINICIAN, NOW.minus(Duration.ofDays(30)), NOW)).thenReturn(List.of());

        assertThat(service.getCareTeamSummaries(CLINICIAN, 30)).isEmpty();
        verify(repository).findCareTeamSummaries(CLINICIAN, NOW.minus(Duration.ofDays(30)), NOW);
    }

    @Test
    void summaryRejectsAPeriodOutsideOneToNinetyDays() {
        for (int days : new int[] { 0, -1, 91 }) {
            assertThatThrownBy(() -> service.getCareTeamSummaries(CLINICIAN, days))
                    .isInstanceOf(InvalidFieldException.class);
        }
        verifyNoInteractions(repository);
    }

    @Test
    void summaryPutsPatientsWhoNeedAttentionFirst() {
        when(repository.findCareTeamSummaries(anyLong(), any(), any())).thenReturn(List.of(
                // Sorted by name by the query; the service reorders them.
                row(11, "Ada", 92.0, 1.0, 7.0, 0L), // fine
                row(12, "Bora", 55.0, 2.0, 43.0, 0L), // low time in range
                row(13, "Cem", 90.0, 1.0, 9.0, 2L), // two open alerts
                row(14, "Deniz", 80.0, 6.0, 14.0, 1L), // one alert and too much time below range
                row(15, "Ece", null, null, null, null))); // shares nothing but their name

        List<CareTeamPatientSummaryResponse> list = service.getCareTeamSummaries(CLINICIAN, 14);

        assertThat(list).extracting(CareTeamPatientSummaryResponse::lastName)
                .containsExactly("Cem", "Deniz", "Bora", "Ada", "Ece");
        assertThat(list).extracting(CareTeamPatientSummaryResponse::needsAttention)
                .containsExactly(true, true, true, false, false);
    }

    @Test
    void summaryFollowsTheConsensusTargets() {
        assertThat(attention(70.0, 3.9, 25.0)).isFalse(); // exactly on the targets
        assertThat(attention(69.9, 0.0, 0.0)).isTrue(); // time in range under 70 %
        assertThat(attention(90.0, 4.0, 0.0)).isTrue(); // time below range 4 % or more
        assertThat(attention(70.0, 0.0, 25.1)).isTrue(); // time above range over 25 %
        assertThat(attention(null, null, null)).isFalse(); // no readings in the period
    }

    @Test
    void summaryAuditsOnlyThePatientsWhoseGlucoseIsShown() {
        when(repository.findCareTeamSummaries(anyLong(), any(), any())).thenReturn(List.of(
                row(11, "Ada", 92.0, 1.0, 7.0, 0L),
                row(15, "Ece", null, null, null, null)));

        service.getCareTeamSummaries(CLINICIAN, 14);

        verify(auditService).patientDataViewed(CLINICIAN, 11, PatientDataType.OVERVIEW, true);
        verifyNoMoreInteractions(auditService);
    }

    private static boolean attention(Double tir, Double tbr, Double tar) {
        return CareTeamPatientSummaryResponse.from(row(1, "X", tir, tbr, tar, 0L)).needsAttention();
    }

    /** tir == null: no glucose permission (no glucose fields); openAlerts == null: no alerts permission. */
    private static CareTeamSummaryRow row(long id, String lastName, Double tir, Double tbr, Double tar,
            Long openAlerts) {
        boolean glucose = tir != null;
        return new CareTeamSummaryRow(id, "First", lastName, false, "TYPE_1", 70, 180, glucose, openAlerts != null,
                glucose ? 120 : null, glucose ? NOW.minus(Duration.ofHours(2)) : null, glucose ? 40L : null,
                glucose ? 140.0 : null, tir, tbr, tar, openAlerts);
    }
}
