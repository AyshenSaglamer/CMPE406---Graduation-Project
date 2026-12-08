package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InOrder;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.TreatmentPlanRequest;
import com.diamate.backend.entity.TreatmentPlan;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.TreatmentPlanRepository;

/** TreatmentPlanService with the real HealthDataAccess; the repository and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class TreatmentPlanServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final LocalDate TODAY = LocalDate.parse("2026-10-05");

    @Mock
    private TreatmentPlanRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private TreatmentPlanService service;

    @BeforeEach
    void setUp() {
        service = new TreatmentPlanService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @Test
    void putClosesOldPlanAndOpensNew() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(TreatmentPlan.class))).thenAnswer(call -> {
            TreatmentPlan plan = call.getArgument(0);
            ReflectionTestUtils.setField(plan, "id", 31L);
            return plan;
        });

        var response = service.replace(CLINICIAN, PATIENT, request(80, 130));

        InOrder order = inOrder(repository);
        order.verify(repository).lockPatientPlans("treatment-plan:" + PATIENT);
        order.verify(repository).closeActivePlans(PATIENT, TODAY);
        order.verify(repository).saveAndFlush(any(TreatmentPlan.class));
        assertThat(response.id()).isEqualTo(31L);
        assertThat(response.clinicianId()).isEqualTo(CLINICIAN);
        assertThat(response.startDate()).isEqualTo(TODAY);
        assertThat(response.endDate()).isNull();
        assertThat(response.isActive()).isTrue();
        assertThat(response.targetGlucoseMin()).isEqualTo(80);
        assertThat(response.basalUnitsPerDay()).isEqualByComparingTo("24.5");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.TREATMENT_PLANS, 31L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void getWithoutPlanIs404() {
        when(patientAccessRepository.canAccess(PATIENT, PATIENT, "reports")).thenReturn(true);
        when(repository.findFirstByPatientIdAndActiveTrueOrderByStartDateDescIdDesc(PATIENT))
                .thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.getActive(PATIENT, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("No active plan");
    }

    @Test
    void getReturnsTheActivePlan() {
        when(patientAccessRepository.canAccess(PATIENT, PATIENT, "reports")).thenReturn(true);
        TreatmentPlan plan = new TreatmentPlan(PATIENT, CLINICIAN, TODAY);
        ReflectionTestUtils.setField(plan, "id", 7L);
        when(repository.findFirstByPatientIdAndActiveTrueOrderByStartDateDescIdDesc(PATIENT))
                .thenReturn(Optional.of(plan));

        assertThat(service.getActive(PATIENT, PATIENT).id()).isEqualTo(7L);
    }

    @Test
    void minAboveMaxIsRejected() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);

        for (TreatmentPlanRequest bad : new TreatmentPlanRequest[] { request(130, 80), request(100, 100) }) {
            assertThatThrownBy(() -> service.replace(CLINICIAN, PATIENT, bad))
                    .isInstanceOf(InvalidFieldException.class);
        }
        verify(repository, never()).closeActivePlans(org.mockito.ArgumentMatchers.anyLong(), any());
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void onlyOneBoundIsAccepted() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(TreatmentPlan.class))).thenAnswer(call -> {
            TreatmentPlan plan = call.getArgument(0);
            ReflectionTestUtils.setField(plan, "id", 32L);
            return plan;
        });

        assertThat(service.replace(CLINICIAN, PATIENT, request(80, null)).targetGlucoseMax()).isNull();
    }

    private static TreatmentPlanRequest request(Integer min, Integer max) {
        return new TreatmentPlanRequest(min, max, new BigDecimal("7.0"), null, null, new BigDecimal("24.5"), null, null);
    }
}
