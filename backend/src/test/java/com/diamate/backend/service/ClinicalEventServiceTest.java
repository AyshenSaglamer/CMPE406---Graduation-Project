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
import java.time.ZoneOffset;
import java.util.Optional;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.ClinicalEventRequest;
import com.diamate.backend.entity.ClinicalEvent;
import com.diamate.backend.entity.ClinicalEventType;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.repository.ClinicalEventRepository;
import com.diamate.backend.repository.PatientAccessRepository;

/** ClinicalEventService with the real HealthDataAccess; the repository and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class ClinicalEventServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final Instant EARLIER = Instant.parse("2026-10-04T08:30:00Z");

    @Mock
    private ClinicalEventRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private ClinicalEventService service;

    @BeforeEach
    void setUp() {
        service = new ClinicalEventService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        // The patient writing their own data has a patient profile (HealthDataAccess.checkCanWriteClinical).
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    @Test
    void endedBeforeOccurredIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(EARLIER, EARLIER.minusSeconds(1))))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("endedAt");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void futureOccurredAtIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(NOW.plusSeconds(3600), null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("occurredAt");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void createByPatientSetsSourceManual() {
        when(repository.saveAndFlush(any(ClinicalEvent.class))).thenAnswer(call -> withId(call.getArgument(0), 100L));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, request(EARLIER, EARLIER));

        assertThat(result.created()).isTrue();
        assertThat(result.log().source()).isEqualTo("MANUAL");
        assertThat(result.log().enteredBy()).isEqualTo(PATIENT);
    }

    @Test
    void createByClinicianSetsSourceClinicianAndAudits() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(ClinicalEvent.class))).thenAnswer(call -> withId(call.getArgument(0), 101L));

        var result = service.create(CLINICIAN, Role.CLINICIAN, PATIENT, request(EARLIER, null));

        assertThat(result.log().source()).isEqualTo("CLINICIAN");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CLINICAL_EVENTS, 101L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void sameClientUuidReturnsExisting() {
        UUID clientUuid = UUID.randomUUID();
        ClinicalEvent existing = withId(new ClinicalEvent(PATIENT, clientUuid, ClinicalSource.MANUAL, PATIENT), 100L);
        existing.update(ClinicalEventType.DKA, EARLIER, null, false, null, null, null);
        when(repository.findByPatientIdAndClientUuid(PATIENT, clientUuid)).thenReturn(Optional.of(existing));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT,
                new ClinicalEventRequest(ClinicalEventType.DKA, EARLIER, null, false, null, null, null, clientUuid));

        assertThat(result.created()).isFalse();
        assertThat(result.log().id()).isEqualTo(100L);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void authorMayUpdate() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        ClinicalEvent stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));
        when(repository.saveAndFlush(stored)).thenReturn(stored);

        var response = service.update(CLINICIAN, PATIENT, 100L, new ClinicalEventRequest(ClinicalEventType.HOSPITALIZATION,
                EARLIER, NOW, true, 45, " City Hospital ", null, null));

        assertThat(response.eventType()).isEqualTo("HOSPITALIZATION");
        assertThat(response.hospitalName()).isEqualTo("City Hospital");
        assertThat(response.requiredAssistance()).isTrue();
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CLINICAL_EVENTS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void updateLeavesSourceAndEnteredByUnchanged() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        ClinicalEvent stored = stored(100L, CLINICIAN);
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
        ClinicalEvent clinicianRecord = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianRecord));
        long caregiver = 4;
        when(patientAccessRepository.canAccess(caregiver, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.update(caregiver, PATIENT, 100L, request(EARLIER, null)))
                .isInstanceOf(NotRecordOwnerException.class);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void otherUserGets403OnDelete() {
        ClinicalEvent clinicianRecord = stored(100L, CLINICIAN);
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
        ClinicalEvent stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));

        service.delete(CLINICIAN, PATIENT, 100L);

        assertThat(stored.getDeletedAt()).isEqualTo(NOW);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CLINICAL_EVENTS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_DELETED);
    }

    // ---------- helpers ----------

    private static ClinicalEventRequest request(Instant occurredAt, Instant endedAt) {
        return new ClinicalEventRequest(ClinicalEventType.ER_VISIT, occurredAt, endedAt, false, null, null, null,
                null);
    }

    private static ClinicalEvent stored(long id, long enteredBy) {
        ClinicalEvent e = new ClinicalEvent(PATIENT, null, ClinicalSource.CLINICIAN, enteredBy);
        e.update(ClinicalEventType.ER_VISIT, EARLIER, null, false, null, null, null);
        return withId(e, id);
    }

    private static ClinicalEvent withId(ClinicalEvent e, long id) {
        ReflectionTestUtils.setField(e, "id", id);
        return e;
    }
}
