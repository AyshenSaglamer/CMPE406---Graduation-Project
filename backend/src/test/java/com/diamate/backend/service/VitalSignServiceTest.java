package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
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

import com.diamate.backend.api.dto.request.VitalSignRequest;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.VitalSign;
import com.diamate.backend.entity.VitalSource;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.VitalSignRepository;

/** VitalSignService with the real HealthDataAccess; the repository and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class VitalSignServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final Instant EARLIER = Instant.parse("2026-10-04T08:30:00Z");

    @Mock
    private VitalSignRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private VitalSignService service;

    @BeforeEach
    void setUp() {
        service = new VitalSignService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        // The patient writing their own data has a patient profile (HealthDataAccess.checkCanWriteClinical).
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    @Test
    void atLeastOneMeasurementRequired() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(null, null, null, null, null, false)))
                .isInstanceOf(InvalidFieldException.class);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void bloodPressureNeedsBothValues() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(120, null, 70, null, null, false)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("diastolicMmhg");
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(null, 80, 70, null, null, false)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("systolicMmhg");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void systolicMustExceedDiastolic() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request(80, 80, null, null, null, false)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("systolicMmhg");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void fromDeviceSetsSourceDevice() {
        when(repository.saveAndFlush(any(VitalSign.class))).thenAnswer(call -> withId(call.getArgument(0), 100L));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, request(120, 80, 70, null, null, true));

        assertThat(result.log().source()).isEqualTo("DEVICE");
        ArgumentCaptor<VitalSign> saved = ArgumentCaptor.forClass(VitalSign.class);
        verify(repository).saveAndFlush(saved.capture());
        assertThat(saved.getValue().getSource()).isEqualTo(VitalSource.DEVICE);
    }

    @Test
    void createByClinicianSetsSourceClinicianAndAudits() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(VitalSign.class))).thenAnswer(call -> withId(call.getArgument(0), 101L));

        var result = service.create(CLINICIAN, Role.CLINICIAN, PATIENT, request(null, null, null, new BigDecimal("70.5"), null, false));

        assertThat(result.log().source()).isEqualTo("CLINICIAN");
        assertThat(result.log().enteredBy()).isEqualTo(CLINICIAN);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.VITAL_SIGNS, 101L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void sameClientUuidReturnsExisting() {
        UUID clientUuid = UUID.randomUUID();
        VitalSign existing = withId(new VitalSign(PATIENT, clientUuid, VitalSource.MANUAL, PATIENT), 100L);
        existing.update(EARLIER, 120, 80, null, null, null, null);
        when(repository.findByPatientIdAndClientUuid(PATIENT, clientUuid)).thenReturn(Optional.of(existing));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT,
                new VitalSignRequest(EARLIER, 120, 80, null, null, null, null, null, clientUuid));

        assertThat(result.created()).isFalse();
        assertThat(result.log().id()).isEqualTo(100L);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void futureMeasuredAtIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT,
                new VitalSignRequest(NOW.plusSeconds(3600), 120, 80, null, null, null, null, null, null)))
                .isInstanceOf(InvalidFieldException.class);
    }

    @Test
    void authorUpdatesAndTheChangeIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        VitalSign stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));
        when(repository.saveAndFlush(stored)).thenReturn(stored);

        var response = service.update(CLINICIAN, PATIENT, 100L,
                new VitalSignRequest(EARLIER, 130, 85, 72, null, null, null, " morning ", null));

        assertThat(response.systolicMmhg()).isEqualTo(130);
        assertThat(response.notes()).isEqualTo("morning");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.VITAL_SIGNS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void otherUserGets403OnDelete() {
        VitalSign clinicianRecord = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianRecord));
        // a caregiver with write access who did not enter the record
        long caregiver = 4;
        when(patientAccessRepository.canAccess(caregiver, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.delete(caregiver, PATIENT, 100L))
                .isInstanceOf(NotRecordOwnerException.class);
        assertThat(clinicianRecord.getDeletedAt()).isNull();
    }

    @Test
    void authorDeletesAndTheChangeIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        VitalSign stored = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(stored));

        service.delete(CLINICIAN, PATIENT, 100L);

        assertThat(stored.getDeletedAt()).isEqualTo(NOW);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.VITAL_SIGNS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_DELETED);
    }

    // ---------- helpers ----------

    private static VitalSignRequest request(Integer sys, Integer dia, Integer hr, BigDecimal weight, BigDecimal waist,
            boolean fromDevice) {
        return new VitalSignRequest(EARLIER, sys, dia, hr, weight, waist, fromDevice, null, null);
    }

    private static VitalSign stored(long id, long enteredBy) {
        VitalSign v = new VitalSign(PATIENT, null, VitalSource.CLINICIAN, enteredBy);
        v.update(EARLIER, 120, 80, null, null, null, null);
        return withId(v, id);
    }

    private static VitalSign withId(VitalSign v, long id) {
        ReflectionTestUtils.setField(v, "id", id);
        return v;
    }
}
