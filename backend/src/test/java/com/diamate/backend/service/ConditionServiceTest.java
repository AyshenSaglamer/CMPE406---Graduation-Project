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
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.Pageable;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.ConditionRequest;
import com.diamate.backend.entity.ClinicalSource;
import com.diamate.backend.entity.ConditionCode;
import com.diamate.backend.entity.ConditionKind;
import com.diamate.backend.entity.ConditionStatus;
import com.diamate.backend.entity.PatientCondition;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.PatientConditionRepository;

/** ConditionService with the real HealthDataAccess; the repository and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class ConditionServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final LocalDate TODAY = LocalDate.parse("2026-10-05");

    @Mock
    private PatientConditionRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private ConditionService service;

    @BeforeEach
    void setUp() {
        service = new ConditionService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        // The patient writing their own data has a patient profile (HealthDataAccess.checkCanWriteClinical).
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    @Test
    void defaultStatusIsActive() {
        when(repository.saveAndFlush(any(PatientCondition.class))).thenAnswer(call -> withId(call.getArgument(0), 100L));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT,
                new ConditionRequest(ConditionKind.ALLERGY, null, "Penicillin", null, null, null, null));

        assertThat(result.created()).isTrue();
        assertThat(result.log().status()).isEqualTo("ACTIVE");
        assertThat(result.log().source()).isEqualTo("MANUAL");
        assertThat(result.log().conditionCode()).isNull();
    }

    @Test
    void statusFilterReturnsOnlyActive() {
        when(patientAccessRepository.canAccess(PATIENT, PATIENT, PatientDataType.CLINICAL.permission())).thenReturn(true);
        PatientCondition active = stored(100L, CLINICIAN, ConditionStatus.ACTIVE);
        when(repository.findByStatus(any(Long.class), any(), any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(active)));

        var page = service.list(PATIENT, PATIENT, ConditionStatus.ACTIVE, 0, 50);

        ArgumentCaptor<ConditionStatus> status = ArgumentCaptor.forClass(ConditionStatus.class);
        verify(repository).findByStatus(any(Long.class), status.capture(), any(Pageable.class));
        assertThat(status.getValue()).isEqualTo(ConditionStatus.ACTIVE);
        assertThat(page.items()).extracting("status").containsOnly("ACTIVE");
    }

    @Test
    void futureSinceDateIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, new ConditionRequest(
                ConditionKind.COMORBIDITY, ConditionCode.CKD, "CKD", null, TODAY.plusDays(1), null, null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("sinceDate");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void sinceDateBefore1900IsRejected() {
        when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);

        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, new ConditionRequest(
                ConditionKind.COMORBIDITY, ConditionCode.CKD, "CKD", null, LocalDate.of(1899, 12, 31), null, null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("sinceDate");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void clinicianCreatesWithSourceClinicianAndTheCreateIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(PatientCondition.class))).thenAnswer(call -> withId(call.getArgument(0), 101L));

        var result = service.create(CLINICIAN, Role.CLINICIAN, PATIENT, new ConditionRequest(ConditionKind.COMORBIDITY,
                ConditionCode.HYPERTENSION, "Hypertension", ConditionStatus.RESOLVED, TODAY, " stable ", null));

        assertThat(result.log().source()).isEqualTo("CLINICIAN");
        assertThat(result.log().enteredBy()).isEqualTo(CLINICIAN);
        assertThat(result.log().status()).isEqualTo("RESOLVED");
        assertThat(result.log().notes()).isEqualTo("stable");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CONDITIONS, 101L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void sameClientUuidReturnsExisting() {
        UUID clientUuid = UUID.randomUUID();
        PatientCondition existing = withId(new PatientCondition(PATIENT, clientUuid, ClinicalSource.MANUAL, PATIENT), 100L);
        existing.update(ConditionKind.ALLERGY, null, "Latex", ConditionStatus.ACTIVE, null, null);
        when(repository.findByPatientIdAndClientUuid(PATIENT, clientUuid)).thenReturn(Optional.of(existing));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT,
                new ConditionRequest(ConditionKind.ALLERGY, null, "Latex", null, null, null, clientUuid));

        assertThat(result.created()).isFalse();
        assertThat(result.log().id()).isEqualTo(100L);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void updateReplacesFieldsAndLeavesSourceAndEnteredByUnchanged() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        PatientCondition stored = stored(100L, CLINICIAN, ConditionStatus.ACTIVE);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));
        when(repository.saveAndFlush(stored)).thenReturn(stored);

        var response = service.update(CLINICIAN, PATIENT, 100L, new ConditionRequest(ConditionKind.FAMILY_HISTORY,
                null, "Father: T2D", ConditionStatus.RESOLVED, null, null, null));

        assertThat(response.kind()).isEqualTo("FAMILY_HISTORY");
        assertThat(response.status()).isEqualTo("RESOLVED");
        assertThat(response.source()).isEqualTo("CLINICIAN");
        assertThat(response.enteredBy()).isEqualTo(CLINICIAN);
        assertThat(stored.getSource()).isEqualTo(ClinicalSource.CLINICIAN);
        assertThat(stored.getEnteredBy()).isEqualTo(CLINICIAN);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CONDITIONS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void otherUserGets403OnUpdateAndDelete() {
        PatientCondition clinicianRecord = stored(100L, CLINICIAN, ConditionStatus.ACTIVE);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianRecord));
        long caregiver = 4;
        when(patientAccessRepository.canAccess(caregiver, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.update(caregiver, PATIENT, 100L,
                new ConditionRequest(ConditionKind.ALLERGY, null, "x", null, null, null, null)))
                .isInstanceOf(NotRecordOwnerException.class);
        assertThatThrownBy(() -> service.delete(caregiver, PATIENT, 100L)).isInstanceOf(NotRecordOwnerException.class);
        verify(repository, never()).saveAndFlush(any());
        assertThat(clinicianRecord.getDeletedAt()).isNull();
    }

    @Test
    void authorDeletesAndTheChangeIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        PatientCondition stored = stored(100L, CLINICIAN, ConditionStatus.ACTIVE);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));

        service.delete(CLINICIAN, PATIENT, 100L);

        assertThat(stored.getDeletedAt()).isEqualTo(NOW);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CONDITIONS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_DELETED);
    }

    private static PatientCondition stored(long id, long enteredBy, ConditionStatus status) {
        PatientCondition c = new PatientCondition(PATIENT, null, ClinicalSource.CLINICIAN, enteredBy);
        c.update(ConditionKind.COMORBIDITY, ConditionCode.HYPERTENSION, "Hypertension", status, null, null);
        return withId(c, id);
    }

    private static PatientCondition withId(PatientCondition c, long id) {
        ReflectionTestUtils.setField(c, "id", id);
        return c;
    }
}
