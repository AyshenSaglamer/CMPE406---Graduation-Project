package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.RecommendationResponse;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.RecommendationRepository;
import com.diamate.backend.repository.RecommendationRepository.RecommendationRow;

/**
 * Who may read, write and mark a doctor's notes: any doctor on the patient's care team, no data permission needed.
 * The SQL is checked in CareAccessIntegrationTest.
 */
@ExtendWith(MockitoExtension.class)
class RecommendationServiceTest {

    private static final long CLINICIAN = 2;
    private static final long PATIENT = 5;
    private static final long NOTE = 70;
    private static final Instant WRITTEN = Instant.parse("2026-12-03T09:00:00Z");

    @Mock
    private RecommendationRepository repository;

    @Mock
    private PatientAccessRepository patientAccess;

    @Mock
    private AuditService auditService;

    private RecommendationService service;

    @BeforeEach
    void setUp() {
        service = new RecommendationService(repository, patientAccess, new HealthDataAccess(patientAccess, auditService));
    }

    @Test
    void aDoctorOnTheCareTeamWritesATrimmedNote() {
        when(patientAccess.isCareTeamClinician(CLINICIAN, PATIENT)).thenReturn(true);
        when(repository.insert(PATIENT, CLINICIAN, "Walk 20 minutes after dinner.")).thenReturn(NOTE);
        when(repository.find(PATIENT, NOTE)).thenReturn(Optional.of(row(null)));

        RecommendationResponse note = service.create(CLINICIAN, PATIENT, "  Walk 20 minutes after dinner.\n");

        assertThat(note.id()).isEqualTo(NOTE);
        assertThat(note.clinicianLastName()).isEqualTo("Kaya");
        // No data permission is asked for: being on the care team is enough.
        verify(patientAccess, never()).canAccess(anyLong(), anyLong(), anyString());
    }

    @Test
    void aDoctorNotOnTheCareTeamGets404AndNothingIsSaved() {
        when(patientAccess.isCareTeamClinician(CLINICIAN, PATIENT)).thenReturn(false);

        assertThatThrownBy(() -> service.create(CLINICIAN, PATIENT, "Hi"))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found");
        verify(repository, never()).insert(anyLong(), anyLong(), anyString());
    }

    @Test
    void nobodyWritesANoteToThemself() {
        assertThatThrownBy(() -> service.create(PATIENT, PATIENT, "Hi"))
                .isInstanceOf(ResourceNotFoundException.class);
        verify(repository, never()).insert(anyLong(), anyLong(), anyString());
        verifyNoInteractions(patientAccess);
    }

    @Test
    void thePatientReadsTheirNotesWithoutACheckOrAuditRow() {
        when(repository.count(PATIENT)).thenReturn(3L);
        when(repository.findPage(PATIENT, 2, 0)).thenReturn(List.of(row(null), row(WRITTEN)));

        PageResponse<RecommendationResponse> page = service.list(PATIENT, PATIENT, 0, 2);

        assertThat(page.items()).hasSize(2);
        assertThat(page.totalElements()).isEqualTo(3);
        assertThat(page.totalPages()).isEqualTo(2);
        verifyNoInteractions(patientAccess, auditService);
    }

    @Test
    void aDoctorOnTheCareTeamReadsTheNotesAndTheReadIsAudited() {
        when(patientAccess.isCareTeamClinician(CLINICIAN, PATIENT)).thenReturn(true);
        when(repository.count(PATIENT)).thenReturn(1L);
        when(repository.findPage(PATIENT, 50, 0)).thenReturn(List.of(row(null)));

        assertThat(service.list(CLINICIAN, PATIENT, 0, 50).items()).hasSize(1);
        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.RECOMMENDATIONS, true);
    }

    @Test
    void anyoneElseGets404BeforeAnyRead() {
        when(patientAccess.isCareTeamClinician(CLINICIAN, PATIENT)).thenReturn(false);

        assertThatThrownBy(() -> service.list(CLINICIAN, PATIENT, 0, 50))
                .isInstanceOf(ResourceNotFoundException.class);
        verify(repository, never()).findPage(anyLong(), anyInt(), anyLong());
        verifyNoInteractions(auditService);
    }

    @Test
    void aBadPageIs400BeforeAnyRead() {
        assertThatThrownBy(() -> service.list(PATIENT, PATIENT, -1, 50)).isInstanceOf(InvalidFieldException.class);
        assertThatThrownBy(() -> service.list(PATIENT, PATIENT, 0, 0)).isInstanceOf(InvalidFieldException.class);
        verify(repository, never()).count(anyLong());
    }

    @Test
    void thePatientMarksTheirNoteAsRead() {
        when(repository.find(PATIENT, NOTE)).thenReturn(Optional.of(row(null)), Optional.of(row(WRITTEN)));

        RecommendationResponse note = service.markRead(PATIENT, PATIENT, NOTE);

        verify(repository).markRead(PATIENT, NOTE);
        assertThat(note.readAt()).isEqualTo(WRITTEN);
    }

    @Test
    void onlyThePatientMarksAsReadAndAnUnknownNoteIs404() {
        assertThatThrownBy(() -> service.markRead(CLINICIAN, PATIENT, NOTE))
                .isInstanceOf(ResourceNotFoundException.class);
        when(repository.find(PATIENT, 99)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.markRead(PATIENT, PATIENT, 99))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Recommendation not found");
        verify(repository, never()).markRead(anyLong(), anyLong());
    }

    private static RecommendationRow row(Instant readAt) {
        return new RecommendationRow(NOTE, PATIENT, CLINICIAN, "Elif", "Kaya", "Walk 20 minutes after dinner.",
                WRITTEN, readAt);
    }
}
