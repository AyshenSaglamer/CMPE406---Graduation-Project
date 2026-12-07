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
import org.springframework.beans.BeanUtils;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.LabResultRequest;
import com.diamate.backend.api.dto.response.LabResultResponse;
import com.diamate.backend.entity.LabResult;
import com.diamate.backend.entity.LabSource;
import com.diamate.backend.entity.LabTestType;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.repository.LabResultRepository;
import com.diamate.backend.repository.LabTestTypeRepository;
import com.diamate.backend.repository.PatientAccessRepository;

/** LabResultService with the real HealthDataAccess; the repositories and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class LabResultServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final Instant EARLIER = Instant.parse("2026-10-04T08:30:00Z");

    @Mock
    private LabResultRepository repository;

    @Mock
    private LabTestTypeRepository testTypes;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private LabResultService service;

    @BeforeEach
    void setUp() {
        service = new LabResultService(repository, testTypes, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        // The patient writing their own data has a patient profile (HealthDataAccess.checkCanWriteClinical).
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    @Test
    void createByClinicianSetsSourceClinicianAndAudits() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        catalogue("LDL", "mg/dL");
        when(repository.saveAndFlush(any(LabResult.class))).thenAnswer(call -> withId(call.getArgument(0), 100L));

        var result = service.create(CLINICIAN, Role.CLINICIAN, PATIENT, request("LDL", "mg/dL", null));

        assertThat(result.created()).isTrue();
        assertThat(result.log().source()).isEqualTo("CLINICIAN");
        assertThat(result.log().enteredBy()).isEqualTo(CLINICIAN);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.LAB_RESULTS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void patientCreateIsManualAndNotAudited() {
        catalogue("LDL", "mg/dL");
        when(repository.saveAndFlush(any(LabResult.class))).thenAnswer(call -> withId(call.getArgument(0), 101L));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, request("LDL", "mg/dL", null));

        assertThat(result.log().source()).isEqualTo("MANUAL");
        verify(auditService, never()).healthLogChanged(any(Long.class), any(Long.class), any(), any(Long.class), any());
    }

    @Test
    void unknownTestTypeIsRejected() {
        when(testTypes.findById("NOPE")).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request("NOPE", null, null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("testType");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void labResultWithOtherUnitIsRejected() {
        catalogue("LDL", "mg/dL");

        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT, request("LDL", "mmol/L", null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("unit");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void missingUnitUsesCatalogueUnit() {
        catalogue("LDL", "mg/dL");
        when(repository.saveAndFlush(any(LabResult.class))).thenAnswer(call -> withId(call.getArgument(0), 102L));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, request("LDL", null, null));

        assertThat(result.log().unit()).isEqualTo("mg/dL");
        ArgumentCaptor<LabResult> saved = ArgumentCaptor.forClass(LabResult.class);
        verify(repository).saveAndFlush(saved.capture());
        assertThat(saved.getValue().getUnit()).isEqualTo("mg/dL");
    }

    @Test
    void sameClientUuidReturnsExisting() {
        UUID clientUuid = UUID.randomUUID();
        catalogue("LDL", "mg/dL");
        LabResult existing = withId(new LabResult(PATIENT, clientUuid, LabSource.MANUAL, PATIENT), 100L);
        existing.update("LDL", new BigDecimal("120"), "mg/dL", EARLIER, null);
        when(repository.findByPatientIdAndClientUuid(PATIENT, clientUuid)).thenReturn(Optional.of(existing));

        var result = service.create(PATIENT, Role.PATIENT, PATIENT, request("LDL", "mg/dL", clientUuid));

        assertThat(result.created()).isFalse();
        assertThat(result.log().id()).isEqualTo(100L);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void patientCannotUpdateClinicianLabResult() {
        LabResult clinicianResult = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianResult));

        assertThatThrownBy(() -> service.update(PATIENT, PATIENT, 100L, request("LDL", "mg/dL", null)))
                .isInstanceOf(NotRecordOwnerException.class);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void authorUpdatesAndTheChangeIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        LabResult clinicianResult = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianResult));
        catalogue("LDL", "mg/dL");
        when(repository.saveAndFlush(clinicianResult)).thenReturn(clinicianResult);

        LabResultResponse response = service.update(CLINICIAN, PATIENT, 100L,
                new LabResultRequest("LDL", new BigDecimal("95.5"), null, EARLIER, " fasting ", null));

        assertThat(response.value()).isEqualByComparingTo("95.5");
        assertThat(response.notes()).isEqualTo("fasting");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.LAB_RESULTS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void patientCanDeleteOrphanedResultWhoseAuthorLostWriteAccess() {
        LabResult clinicianResult = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(clinicianResult));
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(false);

        service.delete(PATIENT, PATIENT, 100L);

        assertThat(clinicianResult.getDeletedAt()).isEqualTo(NOW);
        verify(auditService).healthLogChanged(PATIENT, PATIENT, PatientDataType.LAB_RESULTS, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_DELETED);
    }

    @Test
    void futureTakenAtIsRejected() {
        assertThatThrownBy(() -> service.create(PATIENT, Role.PATIENT, PATIENT,
                new LabResultRequest("LDL", BigDecimal.TEN, null, NOW.plusSeconds(3600), null, null)))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessage("Time must not be in the future");
        verify(repository, never()).saveAndFlush(any());
    }

    // ---------- helpers ----------

    private static LabResultRequest request(String testType, String unit, UUID clientUuid) {
        return new LabResultRequest(testType, new BigDecimal("120"), unit, EARLIER, null, clientUuid);
    }

    private void catalogue(String code, String unit) {
        LabTestType type = BeanUtils.instantiateClass(LabTestType.class);
        ReflectionTestUtils.setField(type, "code", code);
        ReflectionTestUtils.setField(type, "defaultUnit", unit);
        when(testTypes.findById(code)).thenReturn(Optional.of(type));
    }

    private static LabResult stored(long id, long enteredBy) {
        LabResult result = new LabResult(PATIENT, null, LabSource.CLINICIAN, enteredBy);
        result.update("LDL", new BigDecimal("120"), "mg/dL", EARLIER, null);
        return withId(result, id);
    }

    // In production the id (and the timestamps) come from the database.
    private static LabResult withId(LabResult result, long id) {
        ReflectionTestUtils.setField(result, "id", id);
        return result;
    }
}
