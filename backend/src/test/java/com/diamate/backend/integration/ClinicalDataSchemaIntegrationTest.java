package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.math.BigDecimal;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;

import com.diamate.backend.api.dto.request.CareInvitationRequest;
import com.diamate.backend.entity.Role;

/** The clinical follow-up schema (V14) with the real database. */
class ClinicalDataSchemaIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private JdbcTemplate jdbc;

    private long patient() {
        return register("Pia", Role.PATIENT);
    }

    @Test
    void labCatalogueHasAllSpecCodes() {
        List<String> codes = jdbc.queryForList("SELECT code FROM lab_test_types", String.class);
        assertThat(codes).contains("HBA1C", "FASTING_GLUCOSE", "POSTPRANDIAL_GLUCOSE_2H", "BLOOD_KETONE", "OTHER",
                "LDL", "HDL", "TRIGLYCERIDES", "TOTAL_CHOLESTEROL", "CREATININE", "EGFR", "UACR", "ALT", "AST",
                "SODIUM", "POTASSIUM", "TSH", "VITAMIN_B12", "HEMOGLOBIN", "C_PEPTIDE", "GAD_ANTIBODY",
                "URINE_GLUCOSE", "URINE_KETONE");
        assertThat(jdbc.queryForObject("SELECT target_max FROM lab_test_types WHERE code='HBA1C'", BigDecimal.class))
                .isEqualByComparingTo("7");
        assertThat(jdbc.queryForObject("SELECT target_max FROM lab_test_types WHERE code='UACR'", BigDecimal.class))
                .isEqualByComparingTo("30");
    }

    @Test
    void newLabTestTypeIsAccepted() {
        long p = patient();
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'LDL', 95, 'mg/dL', now())", p);
        assertThat(jdbc.queryForObject(
                "SELECT count(*) FROM lab_results WHERE patient_id = ? AND test_type = 'LDL'", Integer.class, p))
                .isEqualTo(1);
    }

    @Test
    void unknownTestTypeIsRejected() {
        long p = patient();
        assertThatThrownBy(() -> jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'NOT_A_TEST', 1, 'mg/dL', now())", p))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("fk_lab_results_test_type");
    }

    private int insertVitals(long p, String sys, String dia, String hr, String kg, String waist) {
        return jdbc.update("INSERT INTO vital_signs (patient_id, measured_at, systolic_mmhg, diastolic_mmhg, "
                + "heart_rate_bpm, weight_kg, waist_cm) VALUES (?, now(), " + sys + ", " + dia + ", " + hr + ", "
                + kg + ", " + waist + ")", p);
    }

    @Test
    void vitalSignsAcceptAFullMeasurement() {
        long p = patient();
        assertThat(insertVitals(p, "135", "85", "72", "81.5", "98")).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM vital_signs WHERE patient_id = ? AND source = 'MANUAL'",
                Integer.class, p)).isEqualTo(1);
    }

    @Test
    void vitalSignsNeedAtLeastOneValue() {
        long p = patient();
        assertThatThrownBy(() -> insertVitals(p, "NULL", "NULL", "NULL", "NULL", "NULL"))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ck_vitals_any");
    }

    @Test
    void bloodPressureNeedsBothValuesAndSystolicAboveDiastolic() {
        long p = patient();
        assertThatThrownBy(() -> insertVitals(p, "130", "NULL", "NULL", "NULL", "NULL"))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ck_vitals_bp_pair");
        assertThatThrownBy(() -> insertVitals(p, "80", "90", "NULL", "NULL", "NULL"))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ck_vitals_bp_order");
    }

    @Test
    void screeningsEventsConditionsAndNotesAcceptValidRows() {
        long p = patient();
        long doc = register("Doc", Role.CLINICIAN);
        assertThat(jdbc.update("INSERT INTO screenings (patient_id, screening_type, performed_on, result, next_due_on) "
                + "VALUES (?, 'EYE_RETINOPATHY', current_date, 'NORMAL', current_date + interval '1 year')", p))
                .isEqualTo(1);
        assertThat(jdbc.update("INSERT INTO clinical_events (patient_id, event_type, occurred_at, required_assistance, "
                + "glucose_value_mgdl) VALUES (?, 'SEVERE_HYPOGLYCEMIA', now(), true, 38)", p)).isEqualTo(1);
        assertThat(jdbc.update("INSERT INTO patient_conditions (patient_id, kind, condition_code, name) "
                + "VALUES (?, 'COMORBIDITY', 'HYPERTENSION', 'Hipertansiyon')", p)).isEqualTo(1);
        assertThat(jdbc.update("INSERT INTO clinical_notes (patient_id, clinician_id, note_type, note) "
                + "VALUES (?, ?, 'IN_PERSON', 'Kontrol iyi')", p, doc)).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT status FROM patient_conditions WHERE patient_id = ?", String.class, p))
                .isEqualTo("ACTIVE");
    }

    @Test
    void unknownEnumValuesAreRejected() {
        long p = patient();
        assertThatThrownBy(() -> jdbc.update("INSERT INTO screenings (patient_id, screening_type, performed_on, result) "
                + "VALUES (?, 'XRAY', current_date, 'NORMAL')", p))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("screenings_screening_type_check");
        assertThatThrownBy(() -> jdbc.update("INSERT INTO clinical_events (patient_id, event_type, occurred_at) "
                + "VALUES (?, 'FLU', now())", p))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("clinical_events_event_type_check");
    }

    @Test
    void vitalSignsClientUuidIsUniquePerPatient() {
        long p = patient();
        String uuid = "'7d1c2a54-0f4e-4b8e-9a53-1d2f3e4a5b6c'";
        String sql = "INSERT INTO vital_signs (patient_id, measured_at, weight_kg, client_uuid) "
                + "VALUES (?, now(), 80, " + uuid + ")";
        jdbc.update(sql, p);
        assertThatThrownBy(() -> jdbc.update(sql, p))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ux_vital_signs_client_uuid");
        String noUuid = "INSERT INTO vital_signs (patient_id, measured_at, weight_kg) VALUES (?, now(), 80)";
        jdbc.update(noUuid, p);
        jdbc.update(noUuid, p);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM vital_signs WHERE patient_id = ? AND client_uuid IS NULL",
                Integer.class, p)).isEqualTo(2);
    }

    @Test
    void profileAndPlanHaveTheNewColumns() {
        long p = patient();
        jdbc.update("UPDATE patient_profiles SET smoking_status = 'FORMER', hypoglycemia_unawareness = true "
                + "WHERE user_id = ?", p);
        assertThat(jdbc.queryForObject("SELECT smoking_status FROM patient_profiles WHERE user_id = ?",
                String.class, p)).isEqualTo("FORMER");
        assertThat(jdbc.queryForObject("SELECT hypoglycemia_unawareness FROM patient_profiles WHERE user_id = ?",
                Boolean.class, p)).isTrue();
        jdbc.update("INSERT INTO treatment_plans (patient_id, carb_ratio_g_per_unit, correction_factor_mgdl_per_unit) "
                + "VALUES (?, 12, 45)", p);
        assertThat(jdbc.queryForObject("SELECT carb_ratio_g_per_unit FROM treatment_plans WHERE patient_id = ?",
                BigDecimal.class, p)).isEqualByComparingTo("12");
        assertThat(jdbc.queryForObject("SELECT correction_factor_mgdl_per_unit FROM treatment_plans "
                + "WHERE patient_id = ?", BigDecimal.class, p)).isEqualByComparingTo("45");
    }

    private boolean canWriteClinical(long viewer, long patient) {
        return Boolean.TRUE.equals(jdbc.queryForObject("SELECT fn_can_access(?, ?, 'clinical_write')", Boolean.class,
                viewer, patient));
    }

    @Test
    void patientCanWriteOwnClinicalData() {
        long p = patient();
        assertThat(canWriteClinical(p, p)).isTrue();
    }

    @Test
    void clinicianWithReportsCanWriteClinicalData() {
        long p = patient();
        String doctorEmail = email("Doc");
        long doctor = registerWithEmail("Doc", Role.CLINICIAN, doctorEmail);
        share(p, doctor, doctorEmail, new CareInvitationRequest(null, true, false, false, false, true, false, false, null));
        assertThat(canWriteClinical(doctor, p)).isTrue();
    }

    @Test
    void clinicianWithoutReportsCannotWriteClinicalData() {
        long p = patient();
        String doctorEmail = email("Doc");
        long doctor = registerWithEmail("Doc", Role.CLINICIAN, doctorEmail);
        share(p, doctor, doctorEmail, new CareInvitationRequest(null, true, false, false, false, false, false, false, null));
        assertThat(canWriteClinical(doctor, p)).isFalse();
    }

    @Test
    void caregiverCannotWriteClinicalData() {
        long p = patient();
        String careEmail = email("Care");
        long caregiver = registerWithEmail("Care", Role.CAREGIVER, careEmail);
        share(p, caregiver, careEmail, new CareInvitationRequest(null, true, true, true, true, true, true, false, null));
        assertThat(canWriteClinical(caregiver, p)).isFalse();
    }

    private void glucose(long p, int value, String ago, boolean deleted) {
        jdbc.update("INSERT INTO glucose_logs (patient_id, glucose_value, measurement_time, deleted_at) "
                + "VALUES (?, ?, now() - interval '" + ago + "', " + (deleted ? "now()" : "NULL") + ")", p, value);
    }

    private void fourReadings(long p) {
        glucose(p, 50, "1 day", false);
        glucose(p, 100, "1 day", false);
        glucose(p, 200, "2 days", false);
        glucose(p, 260, "2 days", false);
    }

    @Test
    void glucoseMetricsMatchTheConsensusDefinitions() {
        long p = patient();
        fourReadings(p);
        var row = jdbc.queryForMap("SELECT * FROM v_glucose_metrics_14d WHERE patient_id = ?", p);
        assertThat(row.get("readings")).isEqualTo(4L);
        assertThat(row.get("days_with_data")).isEqualTo(2L);
        assertThat((BigDecimal) row.get("mean_mgdl")).isEqualByComparingTo("152.5");
        assertThat((BigDecimal) row.get("pct_below_54")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("pct_below_70")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("pct_in_range_70_180")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("pct_above_180")).isEqualByComparingTo("50.0");
        assertThat((BigDecimal) row.get("pct_above_250")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("gmi_pct")).isEqualByComparingTo("7.0");
    }

    @Test
    void metricsIgnoreDeletedAndOldReadings() {
        long p = patient();
        fourReadings(p);
        glucose(p, 400, "20 days", false);
        glucose(p, 300, "1 day", true);
        assertThat(jdbc.queryForObject("SELECT readings FROM v_glucose_metrics_14d WHERE patient_id = ?",
                Integer.class, p)).isEqualTo(4);
    }

    @Test
    void patientWithoutReadingsHasNoMetricsRow() {
        long p = patient();
        assertThat(jdbc.queryForObject("SELECT count(*) FROM v_glucose_metrics_14d WHERE patient_id = ?",
                Integer.class, p)).isZero();
    }

    @Test
    void latestLabShowsNewestValueAndTargetFlag() {
        long p = patient();
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'LDL', 140, 'mg/dL', now() - interval '60 days')", p);
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'LDL', 90, 'mg/dL', now())", p);
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'C_PEPTIDE', 1.1, 'ng/mL', now())", p);
        var ldl = jdbc.queryForMap("SELECT * FROM v_latest_lab_results WHERE patient_id = ? AND test_type = 'LDL'", p);
        assertThat((BigDecimal) ldl.get("value")).isEqualByComparingTo("90");
        assertThat(ldl.get("out_of_target")).isEqualTo(false);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM v_latest_lab_results WHERE patient_id = ? "
                + "AND test_type = 'LDL'", Integer.class, p)).isEqualTo(1);
        var cp = jdbc.queryForMap("SELECT * FROM v_latest_lab_results WHERE patient_id = ? "
                + "AND test_type = 'C_PEPTIDE'", p);
        assertThat(cp.get("out_of_target")).isNull();
    }

    @Test
    void clinicalSummaryShowsBmiAndOverdueScreenings() {
        long p = patient();
        jdbc.update("UPDATE patient_profiles SET height_cm = 170 WHERE user_id = ?", p);
        insertVitals(p, "NULL", "NULL", "NULL", "72.3", "NULL");
        jdbc.update("INSERT INTO screenings (patient_id, screening_type, performed_on, result, next_due_on) "
                + "VALUES (?, 'FOOT_EXAM', current_date - 400, 'NORMAL', current_date - 1)", p);
        var row = jdbc.queryForMap("SELECT * FROM v_patient_clinical_summary WHERE patient_id = ?", p);
        assertThat((BigDecimal) row.get("bmi")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("last_weight_kg")).isEqualByComparingTo("72.3");
        assertThat(row.get("overdue_screenings")).isEqualTo(1);
        assertThat(row.get("active_conditions")).isEqualTo(0);
    }

    @Test
    void glucoseMetricsBoundariesAreInclusiveAsSpecified() {
        long p = patient();
        for (int v : new int[] {54, 70, 180, 250}) {
            glucose(p, v, "1 day", false);
        }
        var row = jdbc.queryForMap("SELECT * FROM v_glucose_metrics_14d WHERE patient_id = ?", p);
        assertThat((BigDecimal) row.get("pct_below_54")).isEqualByComparingTo("0.0");
        assertThat((BigDecimal) row.get("pct_below_70")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("pct_in_range_70_180")).isEqualByComparingTo("50.0");
        assertThat((BigDecimal) row.get("pct_above_180")).isEqualByComparingTo("25.0");
        assertThat((BigDecimal) row.get("pct_above_250")).isEqualByComparingTo("0.0");
    }

    @Test
    void clinicalSummaryBmiIsNullWhenOutOfRange() {
        long p = patient();
        jdbc.update("UPDATE patient_profiles SET height_cm = 40, weight_kg = 200 WHERE user_id = ?", p);
        insertVitals(p, "NULL", "NULL", "NULL", "200", "NULL");
        var row = jdbc.queryForMap("SELECT * FROM v_patient_clinical_summary WHERE patient_id = ?", p);
        assertThat(row.get("bmi")).isNull();
    }

    @Test
    void updateBumpsUpdatedAtOnClinicalTables() {
        long p = patient();
        String old = "now() - interval '1 hour'";
        jdbc.update("INSERT INTO vital_signs (patient_id, measured_at, heart_rate_bpm, created_at, updated_at) "
                + "VALUES (?, now(), 70, " + old + ", " + old + ")", p);
        jdbc.update("INSERT INTO screenings (patient_id, screening_type, performed_on, result, created_at, updated_at) "
                + "VALUES (?, 'FOOT_EXAM', current_date, 'NORMAL', " + old + ", " + old + ")", p);
        jdbc.update("INSERT INTO clinical_events (patient_id, event_type, occurred_at, created_at, updated_at) "
                + "VALUES (?, 'ER_VISIT', now(), " + old + ", " + old + ")", p);
        jdbc.update("INSERT INTO patient_conditions (patient_id, kind, name, created_at, updated_at) "
                + "VALUES (?, 'ALLERGY', 'Penicillin', " + old + ", " + old + ")", p);
        jdbc.update("INSERT INTO clinical_notes (patient_id, note_type, note, created_at, updated_at) "
                + "VALUES (?, 'PHONE', 'x', " + old + ", " + old + ")", p);
        for (String table : new String[] {"vital_signs", "screenings", "clinical_events", "patient_conditions",
                "clinical_notes"}) {
            jdbc.update("UPDATE " + table + " SET created_at = created_at WHERE patient_id = ?", p);
            assertThat(jdbc.queryForObject("SELECT updated_at > created_at FROM " + table + " WHERE patient_id = ?",
                    Boolean.class, p)).as(table).isTrue();
        }
    }

    @Test
    void labInADifferentUnitHasNoTargetFlag() {
        long p = patient();
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'FASTING_GLUCOSE', 6.5, 'mmol/L', now())", p);
        var row = jdbc.queryForMap("SELECT * FROM v_latest_lab_results WHERE patient_id = ? "
                + "AND test_type = 'FASTING_GLUCOSE'", p);
        assertThat(row.get("out_of_target")).isNull();
    }

    @Test
    void deletedScreeningsAndConditionsAreNotCounted() {
        long p = patient();
        jdbc.update("INSERT INTO screenings (patient_id, screening_type, performed_on, result, next_due_on, deleted_at) "
                + "VALUES (?, 'FOOT_EXAM', current_date - 400, 'NORMAL', current_date - 1, now())", p);
        jdbc.update("INSERT INTO patient_conditions (patient_id, kind, name, deleted_at) "
                + "VALUES (?, 'COMORBIDITY', 'Hypertension', now())", p);
        var row = jdbc.queryForMap("SELECT * FROM v_patient_clinical_summary WHERE patient_id = ?", p);
        assertThat(row.get("overdue_screenings")).isEqualTo(0);
        assertThat(row.get("active_conditions")).isEqualTo(0);
        jdbc.update("INSERT INTO patient_conditions (patient_id, kind, name) VALUES (?, 'COMORBIDITY', 'CKD')", p);
        assertThat(jdbc.queryForObject("SELECT active_conditions FROM v_patient_clinical_summary WHERE patient_id = ?",
                Integer.class, p)).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT source FROM patient_conditions WHERE name = 'CKD' AND patient_id = ?",
                String.class, p)).isEqualTo("MANUAL");
    }

    @Test
    void deletedLabResultIsNotLatest() {
        long p = patient();
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at) "
                + "VALUES (?, 'LDL', 95, 'mg/dL', now() - interval '10 days')", p);
        jdbc.update("INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at, deleted_at) "
                + "VALUES (?, 'LDL', 150, 'mg/dL', now(), now())", p);

        assertThat(jdbc.queryForObject("SELECT value FROM v_latest_lab_results WHERE patient_id = ? AND test_type = 'LDL'",
                BigDecimal.class, p)).isEqualByComparingTo("95");
    }

    @Test
    void deletedClinicalNoteDoesNotSetNextVisit() {
        long p = patient();
        long clinician = register("Dora", Role.CLINICIAN);
        jdbc.update("INSERT INTO clinical_notes (patient_id, clinician_id, visit_date, note_type, note, next_visit_date, deleted_at) "
                + "VALUES (?, ?, current_date, 'IN_PERSON', 'n', current_date + 30, now())", p, clinician);

        assertThat(jdbc.queryForObject("SELECT next_visit_date FROM v_patient_clinical_summary WHERE patient_id = ?",
                java.sql.Date.class, p)).isNull();
    }

    @Test
    void labResultClientUuidIsUniquePerPatient() {
        long p = patient();
        String uuid = java.util.UUID.randomUUID().toString();
        String sql = "INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at, client_uuid) "
                + "VALUES (?, 'LDL', 95, 'mg/dL', now(), ?::uuid)";
        jdbc.update(sql, p, uuid);

        assertThatThrownBy(() -> jdbc.update(sql, p, uuid))
                .isInstanceOf(DataIntegrityViolationException.class)
                .hasMessageContaining("ux_lab_results_client_uuid");
    }
}
