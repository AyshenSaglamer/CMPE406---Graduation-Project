package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Optional;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.ScreeningRequest;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.Screening;
import com.diamate.backend.entity.ScreeningResult;
import com.diamate.backend.entity.ScreeningType;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.ScreeningRepository;

/** ScreeningService with the real HealthDataAccess; the repository and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class ScreeningServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final LocalDate TODAY = LocalDate.parse("2026-10-05");
    private static final LocalDate EARLIER = LocalDate.parse("2026-09-01");

    @Mock
    private ScreeningRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private ScreeningService service;

    @BeforeEach
    void setUp() {
        service = new ScreeningService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        // The patient writing their own data has a patient profile (HealthDataAccess.checkCanWriteClinical).
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    @Test
    void nextDueBeforePerformedIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(EARLIER, EARLIER.minusDays(1))))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("nextDueOn");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void futurePerformedOnIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(TODAY.plusDays(1), null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("performedOn");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void nextDueOnTheSameDayIsAccepted() {
        when(repository.saveAndFlush(any(Screening.class))).thenAnswer(call -> withId(call.getArgument(0), 100L));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, request(EARLIER, EARLIER));

        assertThat(result.created()).isTrue();
        assertThat(result.log().source()).isEqualTo("MANUAL");
    }

    @Test
    void clinicianCreatesWithSourceClinician() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(Screening.class))).thenAnswer(call -> withId(call.getArgument(0), 101L));

        var result = service.create(CLINICIAN, Role.CLINICIAN, PATIENT, request(EARLIER, TODAY.plusMonths(6)));

        assertThat(result.log().source()).isEqualTo("CLINICIAN");
        assertThat(result.log().enteredBy()).isEqualTo(CLINICIAN);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.SCREENINGS, 101L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void sameClientUuidReturnsExisting() {
        UUID clientUuid = UUID.randomUUID();
        Screening existing = withId(new Screening(PATIENT, clientUuid, ClinicalSource.MANUAL, PATIENT), 100L);
        existing.update(ScreeningType.FOOT_EXAM, EARLIER, ScreeningResult.NORMAL, null, null, null, null);
        when(repository.findByPatientIdAndClientUuid(PATIENT, clientUuid)).thenReturn(Optional.of(existing));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, new ScreeningRequest(ScreeningType.FOOT_EXAM,
                EARLIER, ScreeningResult.NORMAL, null, null, null, null, clientUuid));

        assertThat(result.created()).isFalse();
        assertThat(result.log().id()).isEqualTo(100L);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void authorUpdatesAndTheChangeIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        Screening stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));
        when(repository.saveAndFlush(stored)).thenReturn(stored);

        var response = service.update(CLINICIAN, PATIENT, 100L, new ScreeningRequest(ScreeningType.NEUROPATHY, EARLIER,
                ScreeningResult.ABNORMAL, " numb ", null, null, null, null));

        assertThat(response.screeningType()).isEqualTo("NEUROPATHY");
        assertThat(response.findings()).isEqualTo("numb");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.SCREENINGS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void updateLeavesSourceAndEnteredByUnchanged() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        Screening stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));
        when(repository.saveAndFlush(stored)).thenReturn(stored);

        var response = service.update(CLINICIAN, PATIENT, 100L, request(EARLIER, null));

        assertThat(response.source()).isEqualTo("CLINICIAN");
        assertThat(response.enteredBy()).isEqualTo(CLINICIAN);
        assertThat(stored.getSource()).isEqualTo(ClinicalSource.CLINICIAN);
        assertThat(stored.getEnteredBy()).isEqualTo(CLINICIAN);
    }

    @Test
    void otherUserGets403OnUpdate() {
        Screening clinicianRecord = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianRecord));
        long caregiver = 4;
        when(patientAccessRepository.canAccess(caregiver, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.update(caregiver, PATIENT, 100L, request(EARLIER, null)))
                .isInstanceOf(NotRecordOwnerException.class);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void otherUserGets403OnDelete() {
        Screening clinicianRecord = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianRecord));
        long caregiver = 4;
        when(patientAccessRepository.canAccess(caregiver, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.delete(caregiver, PATIENT, 100L))
                .isInstanceOf(NotRecordOwnerException.class);
        assertThat(clinicianRecord.getDeletedAt()).isNull();
    }

    @Test
    void authorDeletesAndTheChangeIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        Screening stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));

        service.delete(CLINICIAN, PATIENT, 100L);

        assertThat(stored.getDeletedAt()).isEqualTo(NOW);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.SCREENINGS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_DELETED);
    }

    @Test
    void listWindowIsConvertedToInclusiveUtcDates() {
        when(patientAccessRepository.canAccess(PATIENT, PATIENT, PatientDataType.CLINICAL.permission())).thenReturn(true);
        when(repository.findInRange(any(Long.class), any(), any(), any(), any()))
                .thenReturn(org.springframework.data.domain.Page.empty());

        service.list(PATIENT, PATIENT, ScreeningType.FOOT_EXAM, null, null, 0, 50);

        ArgumentCaptor<LocalDate> from = ArgumentCaptor.forClass(LocalDate.class);
        ArgumentCaptor<LocalDate> to = ArgumentCaptor.forClass(LocalDate.class);
        verify(repository).findInRange(any(Long.class), any(), from.capture(), to.capture(), any());
        assertThat(to.getValue()).isEqualTo(TODAY);
        assertThat(from.getValue()).isEqualTo(TODAY.minusDays(365));
    }

    // ---------- helpers ----------

    private static ScreeningRequest request(LocalDate performedOn, LocalDate nextDueOn) {
        return new ScreeningRequest(ScreeningType.EYE_RETINOPATHY, performedOn, ScreeningResult.NORMAL, null,
                nextDueOn, null, null, null);
    }

    private static Screening stored(long id, long enteredBy) {
        Screening s = new Screening(PATIENT, null, ClinicalSource.CLINICIAN, enteredBy);
        s.update(ScreeningType.FOOT_EXAM, EARLIER, ScreeningResult.NORMAL, null, null, null, null);
        return withId(s, id);
    }

    private static Screening withId(Screening s, long id) {
        ReflectionTestUtils.setField(s, "id", id);
        return s;
    }
}
