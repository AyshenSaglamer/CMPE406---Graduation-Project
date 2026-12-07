package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;

import com.diamate.backend.api.dto.request.CareInvitationRequest;
import com.diamate.backend.api.dto.request.ClinicalEventRequest;
import com.diamate.backend.api.dto.request.ClinicalNoteRequest;
import com.diamate.backend.api.dto.request.ConditionRequest;
import com.diamate.backend.api.dto.request.LabResultRequest;
import com.diamate.backend.api.dto.request.ScreeningRequest;
import com.diamate.backend.api.dto.request.TreatmentPlanRequest;
import com.diamate.backend.entity.ClinicalEventType;
import com.diamate.backend.entity.ConditionKind;
import com.diamate.backend.entity.ConditionStatus;
import com.diamate.backend.entity.NoteType;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.ScreeningResult;
import com.diamate.backend.entity.ScreeningType;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.service.ClinicalEventService;
import com.diamate.backend.service.ClinicalNoteService;
import com.diamate.backend.service.ClinicalSummaryService;
import com.diamate.backend.service.ConditionService;
import com.diamate.backend.service.LabResultService;
import com.diamate.backend.service.ScreeningService;
import com.diamate.backend.service.TreatmentPlanService;

/** The clinical API services (summaries from the views, treatment plan) with the real database. */
class ClinicalApiIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private ClinicalSummaryService summaries;

    @Autowired
    private TreatmentPlanService plans;

    @Autowired
    private LabResultService labs;

    @Autowired
    private ScreeningService screenings;

    @Autowired
    private ClinicalEventService events;

    @Autowired
    private ConditionService conditions;

    @Autowired
    private ClinicalNoteService notes;

    private long patient() {
        return register("Pia", Role.PATIENT);
    }

    /** A clinician with an ACTIVE share that includes reports (so clinical read and write). */
    private long clinicianOf(long patient) {
        String doctorEmail = email("Doc");
        long doctor = registerWithEmail("Doc", Role.CLINICIAN, doctorEmail);
        share(patient, doctor, doctorEmail,
                new CareInvitationRequest(null, true, false, false, false, true, false, false, null));
        return doctor;
    }

    private void glucose(long p, int value, String ago) {
        jdbc.update("INSERT INTO glucose_logs (patient_id, glucose_value, measurement_time) "
                + "VALUES (?, ?, now() - interval '" + ago + "')", p, value);
    }

    private void lab(long p, String type, String value, String unit, String ago) {
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, ?, ?, ?, now() - interval '" + ago + "')", p, type, new BigDecimal(value), unit);
    }

    private static TreatmentPlanRequest plan(int min, int max, String notes) {
        return new TreatmentPlanRequest(min, max, new BigDecimal("7.0"), new BigDecimal("12.5"),
                new BigDecimal("45.0"), new BigDecimal("24.50"), "Glargine 24 U", notes);
    }

    @Test
    void metricsWithoutReadingsReturnZero() {
        long p = patient();

        var metrics = summaries.glucoseMetrics(p, p);

        assertThat(metrics.readings()).isZero();
        assertThat(metrics.daysWithData()).isZero();
        assertThat(metrics.meanMgdl()).isNull();
        assertThat(metrics.pctInRange70To180()).isNull();
    }

    @Test
    void metricsMatchView() {
        long p = patient();
        glucose(p, 50, "1 day");
        glucose(p, 100, "1 day");
        glucose(p, 200, "2 days");
        glucose(p, 260, "2 days");

        var metrics = summaries.glucoseMetrics(p, p);

        assertThat(metrics.readings()).isEqualTo(4);
        assertThat(metrics.daysWithData()).isEqualTo(2);
        assertThat(metrics.meanMgdl()).isEqualByComparingTo("152.5");
        assertThat(metrics.pctBelow54()).isEqualByComparingTo("25.0");
        assertThat(metrics.pctBelow70()).isEqualByComparingTo("25.0");
        assertThat(metrics.pctInRange70To180()).isEqualByComparingTo("25.0");
        assertThat(metrics.pctAbove180()).isEqualByComparingTo("50.0");
        assertThat(metrics.pctAbove250()).isEqualByComparingTo("25.0");
        assertThat(metrics.gmiPct()).isNotNull();
        assertThat(metrics.cvPct()).isNotNull();
    }

    @Test
    void latestLabsReturnsNewest() {
        long p = patient();
        lab(p, "HBA1C", "9.1", "%", "60 days");
        lab(p, "HBA1C", "7.4", "%", "2 days");
        lab(p, "LDL", "95", "mg/dL", "3 days");

        var labs = summaries.latestLabs(p, p);

        assertThat(labs).hasSize(2);
        var hba1c = labs.stream().filter(l -> l.testType().equals("HBA1C")).findFirst().orElseThrow();
        assertThat(hba1c.value()).isEqualByComparingTo("7.4");
        assertThat(hba1c.unit()).isEqualTo("%");
        assertThat(hba1c.takenAt()).isNotNull();
        assertThat(hba1c.displayNameTr()).isNotBlank();
        assertThat(hba1c.targetMax()).isEqualByComparingTo("7");
        assertThat(hba1c.outOfTarget()).isTrue();
    }

    @Test
    void summaryReturnsBmi() {
        long p = patient();
        jdbc.update("UPDATE patient_profiles SET height_cm = 170, weight_kg = 72.5 WHERE user_id = ?", p);

        var summary = summaries.clinicalSummary(p, p);

        assertThat(summary.bmi()).isEqualByComparingTo("25.1");
        assertThat(summary.overdueScreenings()).isZero();
        assertThat(summary.activeConditions()).isZero();
        assertThat(summary.lastSystolicMmhg()).isNull();
        assertThat(summary.nextVisitDate()).isNull();
    }

    @Test
    void summariesAreNotFoundWithoutAccess() {
        long p = patient();
        long stranger = register("Eve", Role.PATIENT);

        assertThatThrownBy(() -> summaries.glucoseMetrics(stranger, p)).isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> summaries.latestLabs(stranger, p)).isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> summaries.clinicalSummary(stranger, p)).isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> plans.getActive(stranger, p)).isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void treatmentPlanReplacesTheActiveOne() {
        long p = patient();
        long doctor = clinicianOf(p);

        var first = plans.replace(doctor, p, plan(80, 130, "first"));
        var second = plans.replace(doctor, p, plan(90, 140, "second"));

        assertThat(first.isActive()).isTrue();
        assertThat(second.id()).isGreaterThan(first.id());
        assertThat(second.clinicianId()).isEqualTo(doctor);
        assertThat(second.createdAt()).isNotNull();
        assertThat(second.updatedAt()).isNotNull();
        assertThat(plans.getActive(p, p).id()).isEqualTo(second.id());
        assertThat(plans.getActive(doctor, p).notes()).isEqualTo("second");
        assertThat(jdbc.queryForObject("SELECT count(*) FROM treatment_plans WHERE patient_id = ? AND is_active",
                Integer.class, p)).isEqualTo(1);
        LocalDate today = LocalDate.now(ZoneOffset.UTC);
        assertThat(jdbc.queryForObject("SELECT end_date FROM treatment_plans WHERE id = ?", LocalDate.class,
                first.id())).isBetween(today.minusDays(1), today.plusDays(1));
    }

    @Test
    void closingAPlanThatStartsInTheFutureKeepsEndDateAtItsStart() {
        long p = patient();
        long doctor = clinicianOf(p);
        jdbc.update("INSERT INTO treatment_plans (patient_id, clinician_id, start_date) "
                + "VALUES (?, ?, current_date + 10)", p, doctor);

        var created = plans.replace(doctor, p, plan(80, 130, null));

        assertThat(jdbc.queryForObject("SELECT is_active FROM treatment_plans WHERE patient_id = ? "
                + "AND start_date > current_date", Boolean.class, p)).isFalse();
        assertThat(jdbc.queryForObject("SELECT end_date = start_date FROM treatment_plans WHERE patient_id = ? "
                + "AND start_date > current_date", Boolean.class, p)).isTrue();
        assertThat(plans.getActive(p, p).id()).isEqualTo(created.id());
    }

    @Test
    void clinicianWithoutShareCannotPutAPlan() {
        long p = patient();
        long stranger = register("Doc2", Role.CLINICIAN);

        assertThatThrownBy(() -> plans.replace(stranger, p, plan(80, 130, null)))
                .isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void getPlanWithoutOneIs404() {
        long p = patient();

        assertThatThrownBy(() -> plans.getActive(p, p)).isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("No active plan");
    }

    private static LabResultRequest labRequest(String type, String value, String unit) {
        return new LabResultRequest(type, new BigDecimal(value), unit, Instant.now().minus(1, ChronoUnit.HOURS), null,
                null);
    }

    private static ScreeningRequest screeningRequest(LocalDate performedOn) {
        return new ScreeningRequest(ScreeningType.FOOT_EXAM, performedOn, ScreeningResult.NORMAL, null, null, null,
                null, null);
    }

    private static ClinicalEventRequest eventRequest(String hospital) {
        return new ClinicalEventRequest(ClinicalEventType.ER_VISIT, Instant.now().minus(2, ChronoUnit.DAYS), null,
                false, null, hospital, null, null);
    }

    private static ConditionRequest conditionRequest(String name, ConditionStatus status) {
        return new ConditionRequest(ConditionKind.COMORBIDITY, null, name, status, null, null, null);
    }

    private static ClinicalNoteRequest noteRequest(String text) {
        return new ClinicalNoteRequest(LocalDate.now(ZoneOffset.UTC).minusDays(1), NoteType.IN_PERSON, text, null);
    }

    private long viewCount(long viewer, long patient, String entityType) {
        return jdbc.queryForObject("SELECT count(*) FROM audit_logs WHERE user_id = ? AND patient_id = ? "
                + "AND action = 'VIEW_PATIENT_DATA' AND entity_type = ?", Long.class, viewer, patient, entityType);
    }

    @Test
    void clinicianWritesPatientReadsButCannotUpdate() {
        long p = patient();
        long doctor = clinicianOf(p);

        var created = labs.create(doctor, Role.CLINICIAN, p, labRequest("LDL", "110", "mg/dL"));

        assertThat(created.created()).isTrue();
        var seen = labs.get(p, p, created.log().id());
        assertThat(seen.source()).isEqualTo("CLINICIAN");
        assertThat(seen.enteredBy()).isEqualTo(doctor);
        assertThat(labs.list(p, p, "LDL", null, null, 0, 50).items()).hasSize(1);
        assertThatThrownBy(() -> labs.update(p, p, seen.id(), labRequest("LDL", "99", "mg/dL")))
                .isInstanceOf(NotRecordOwnerException.class)
                .hasMessage("Only the person who entered this record can change it");
        assertThat(labs.update(doctor, p, seen.id(), labRequest("LDL", "99", "mg/dL")).value())
                .isEqualByComparingTo("99");
    }

    @Test
    void clinicianWithoutReportsGets404OnReadAndWrite() {
        long p = patient();
        String doctorEmail = email("Nodoc");
        long doctor = registerWithEmail("Nodoc", Role.CLINICIAN, doctorEmail);
        share(p, doctor, doctorEmail,
                new CareInvitationRequest(null, true, false, false, false, false, false, false, null));

        assertThatThrownBy(() -> labs.list(doctor, p, null, null, null, 0, 50))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
        assertThatThrownBy(() -> labs.create(doctor, Role.CLINICIAN, p, labRequest("LDL", "110", "mg/dL")))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
        assertThatThrownBy(() -> notes.create(doctor, p, noteRequest("x")))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
        assertThatThrownBy(() -> summaries.clinicalSummary(doctor, p))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
    }

    @Test
    void nonManagingCaregiverCannotWrite() {
        long p = patient();
        String careEmail = email("Care");
        long caregiver = registerWithEmail("Care", Role.CAREGIVER, careEmail);
        share(p, caregiver, careEmail,
                new CareInvitationRequest(null, true, true, true, true, true, true, false, null));

        assertThatThrownBy(() -> labs.create(caregiver, Role.CAREGIVER, p, labRequest("LDL", "110", "mg/dL")))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
        assertThatThrownBy(() -> conditions.create(caregiver, Role.CAREGIVER, p,
                conditionRequest("Hypertension", null))).isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void revokedClinicianRecordCanBeDeletedByPatient() {
        long p = patient();
        String doctorEmail = email("Doc");
        long doctor = registerWithEmail("Doc", Role.CLINICIAN, doctorEmail);
        long relationship = share(p, doctor, doctorEmail,
                new CareInvitationRequest(null, true, false, false, false, true, false, false, null));
        long id = labs.create(doctor, Role.CLINICIAN, p, labRequest("LDL", "110", "mg/dL")).log().id();
        long other = labs.create(doctor, Role.CLINICIAN, p, labRequest("LDL", "120", "mg/dL")).log().id();

        care.revoke(p, relationship);

        assertThatThrownBy(() -> labs.get(doctor, p, id)).isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> labs.update(p, p, id, labRequest("LDL", "90", "mg/dL")))
                .isInstanceOf(NotRecordOwnerException.class);
        labs.delete(p, p, id);
        assertThatThrownBy(() -> labs.get(p, p, id)).isInstanceOf(ResourceNotFoundException.class);
        assertThat(labs.get(p, p, other).value()).isEqualByComparingTo("120");
    }

    @Test
    void readsByClinicianAreAudited() {
        long p = patient();
        long doctor = clinicianOf(p);

        labs.list(doctor, p, null, null, null, 0, 50);

        assertThat(viewCount(doctor, p, "CLINICAL")).isEqualTo(1);
        labs.list(p, p, null, null, null, 0, 50);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM audit_logs WHERE user_id = ? "
                + "AND action = 'VIEW_PATIENT_DATA'", Long.class, p)).isZero();
    }

    @Test
    void labResultsTestTypeFilterWorks() {
        long p = patient();
        labs.create(p, Role.PATIENT, p, labRequest("LDL", "110", "mg/dL"));
        labs.create(p, Role.PATIENT, p, labRequest("HBA1C", "7.2", "%"));

        assertThat(labs.list(p, p, "LDL", null, null, 0, 50).items()).extracting("testType").containsExactly("LDL");
        assertThat(labs.list(p, p, null, null, null, 0, 50).items()).hasSize(2);
        assertThat(labs.list(p, p, "CREATININE", null, null, 0, 50).items()).isEmpty();
    }

    @Test
    void screeningsDateWindowRoundTrip() {
        long p = patient();
        LocalDate performed = LocalDate.now(ZoneOffset.UTC).minusDays(10);
        var created = screenings.create(p, Role.PATIENT, p, screeningRequest(performed)).log();

        assertThat(screenings.list(p, p, null, null, null, 0, 50).items()).extracting("id")
                .containsExactly(created.id());
        Instant start = performed.atStartOfDay().toInstant(ZoneOffset.UTC);
        assertThat(screenings.list(p, p, null, start.minus(1, ChronoUnit.DAYS), start.plus(2, ChronoUnit.DAYS), 0, 50)
                .items()).hasSize(1);
        assertThat(screenings.list(p, p, ScreeningType.FOOT_EXAM, start, start.plus(1, ChronoUnit.DAYS), 0, 50)
                .items()).hasSize(1);
        assertThat(screenings.list(p, p, null, start.plus(3, ChronoUnit.DAYS), start.plus(20, ChronoUnit.DAYS), 0, 50)
                .items()).isEmpty();
        assertThat(screenings.list(p, p, ScreeningType.EYE_RETINOPATHY, null, null, 0, 50).items()).isEmpty();
    }

    @Test
    void clinicalEventsAndConditionsAndNotesRoundTrip() {
        long p = patient();

        var event = events.create(p, Role.PATIENT, p, eventRequest("City Hospital")).log();
        assertThat(events.get(p, p, event.id()).hospitalName()).isEqualTo("City Hospital");
        assertThat(events.list(p, p, null, null, 0, 50).items()).hasSize(1);
        assertThat(events.update(p, p, event.id(), eventRequest("Other Hospital")).hospitalName())
                .isEqualTo("Other Hospital");
        events.delete(p, p, event.id());
        assertThat(events.list(p, p, null, null, 0, 50).items()).isEmpty();
        assertThatThrownBy(() -> events.get(p, p, event.id())).isInstanceOf(ResourceNotFoundException.class);

        var condition = conditions.create(p, Role.PATIENT, p, conditionRequest("Hypertension", null)).log();
        assertThat(condition.status()).isEqualTo("ACTIVE");
        assertThat(conditions.get(p, p, condition.id()).name()).isEqualTo("Hypertension");
        assertThat(conditions.list(p, p, ConditionStatus.ACTIVE, 0, 50).items()).hasSize(1);
        assertThat(conditions.update(p, p, condition.id(), conditionRequest("Hypertension", ConditionStatus.RESOLVED))
                .status()).isEqualTo("RESOLVED");
        assertThat(conditions.list(p, p, ConditionStatus.ACTIVE, 0, 50).items()).isEmpty();
        assertThat(conditions.list(p, p, null, 0, 50).items()).hasSize(1);
        conditions.delete(p, p, condition.id());
        assertThat(conditions.list(p, p, null, 0, 50).items()).isEmpty();

        long doctor = clinicianOf(p);
        var note = notes.create(doctor, p, noteRequest("Review in 3 months"));
        assertThat(notes.get(p, p, note.id()).note()).isEqualTo("Review in 3 months");
        assertThat(notes.list(doctor, p, null, null, 0, 50).items()).hasSize(1);
        assertThat(notes.update(doctor, p, note.id(), noteRequest("Updated")).note()).isEqualTo("Updated");
        assertThatThrownBy(() -> notes.update(p, p, note.id(), noteRequest("Mine")))
                .isInstanceOf(NotRecordOwnerException.class);
        notes.delete(doctor, p, note.id());
        assertThat(notes.list(doctor, p, null, null, 0, 50).items()).isEmpty();
    }

    @Test
    void glucoseMetricsNeedTheGlucosePermissionToo() {
        long p = patient();
        String doctorEmail = email("Rep");
        long doctor = registerWithEmail("Rep", Role.CLINICIAN, doctorEmail);
        share(p, doctor, doctorEmail,
                new CareInvitationRequest(null, false, false, false, false, true, false, false, null));
        glucose(p, 120, "1 day");

        assertThatThrownBy(() -> summaries.glucoseMetrics(doctor, p))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
        assertThat(summaries.clinicalSummary(doctor, p)).isNotNull();
        assertThat(summaries.latestLabs(doctor, p)).isEmpty();
    }

    @Test
    void clinicianLabUpdateIsAuditedAsLabResults() {
        long p = patient();
        long doctor = clinicianOf(p);
        long id = labs.create(doctor, Role.CLINICIAN, p, labRequest("LDL", "110", "mg/dL")).log().id();

        labs.update(doctor, p, id, labRequest("LDL", "99", "mg/dL"));

        assertThat(jdbc.queryForObject("SELECT count(*) FROM audit_logs WHERE user_id = ? AND patient_id = ? "
                + "AND action = 'HEALTH_LOG_UPDATED' AND entity_type = 'LAB_RESULTS' AND entity_id = ?",
                Long.class, doctor, p, String.valueOf(id))).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM audit_logs WHERE user_id = ? "
                + "AND entity_type = 'CLINICAL' AND action LIKE 'HEALTH_LOG%'", Long.class, doctor)).isZero();
    }

    @Test
    void aClinicianCannotWriteClinicalDataToTheirOwnId() {
        long doctor = register("Self", Role.CLINICIAN);

        assertThatThrownBy(() -> labs.create(doctor, Role.CLINICIAN, doctor, labRequest("LDL", "110", "mg/dL")))
                .isInstanceOf(ResourceNotFoundException.class).hasMessage("Patient not found");
    }

    @Test
    void concurrentPlanPutsLeaveOneActivePlan() throws Exception {
        long p = patient();
        long doctor = clinicianOf(p);
        int threads = 8;
        java.util.concurrent.ExecutorService pool = java.util.concurrent.Executors.newFixedThreadPool(threads);
        java.util.concurrent.CountDownLatch start = new java.util.concurrent.CountDownLatch(1);
        try {
            java.util.List<java.util.concurrent.Future<?>> results = new java.util.ArrayList<>();
            for (int i = 0; i < threads; i++) {
                int n = i;
                results.add(pool.submit(() -> {
                    start.await();
                    return plans.replace(doctor, p, plan(80, 130 + n, "put " + n));
                }));
            }
            start.countDown();
            for (var result : results) {
                result.get();
            }
        } finally {
            pool.shutdown();
        }

        assertThat(jdbc.queryForObject("SELECT count(*) FROM treatment_plans WHERE patient_id = ? AND is_active",
                Integer.class, p)).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM treatment_plans WHERE patient_id = ?",
                Integer.class, p)).isEqualTo(threads);
    }

    @Test
    void clinicianWithReportsReadsSummaries() {
        long p = patient();
        long doctor = clinicianOf(p);
        glucose(p, 120, "1 day");
        lab(p, "LDL", "95", "mg/dL", "3 days");

        assertThat(summaries.glucoseMetrics(doctor, p).readings()).isEqualTo(1);
        assertThat(summaries.latestLabs(doctor, p)).hasSize(1);
        assertThat(summaries.clinicalSummary(doctor, p).overdueScreenings()).isZero();
        assertThat(viewCount(doctor, p, "CLINICAL")).isPositive();
    }
}
