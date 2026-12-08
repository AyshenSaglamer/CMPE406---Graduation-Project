-- V15: fixes to V14 found in the final review of the clinical follow-up work (V14 itself is unchanged: it is already
-- applied on existing databases and Flyway checks its checksum).
--
-- 1) updated_at triggers: the baseline (Database/sql/06_app_schema.sql) adds trg_<table>_updated to every table that
--    had updated_at at install time. The V14 tables came later, so they get the same trigger here.
--    (lab_test_types has no updated_at.)
-- 2) v_latest_lab_results.out_of_target is NULL when the stored unit differs from the catalogue's unit (the target
--    range is only valid in that unit).
-- 3) screenings and patient_conditions follow the convention of the other patient-writable tables: client_uuid
--    (idempotent mobile sync) and deleted_at (soft delete); patient_conditions also gets source. Deleted rows do not
--    count in v_patient_clinical_summary.
-- 4) Comments: GMI / CV need enough data; out_of_target uses the catalogue's general target.
-- 5) lab_test_types is a reference catalogue: the application role may read it, not change it.

-- ------------------------------------------------------------------------------------------------------------- 1
CREATE TRIGGER trg_vital_signs_updated       BEFORE UPDATE ON vital_signs       FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_screenings_updated        BEFORE UPDATE ON screenings        FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_clinical_events_updated   BEFORE UPDATE ON clinical_events   FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_patient_conditions_updated BEFORE UPDATE ON patient_conditions FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_clinical_notes_updated    BEFORE UPDATE ON clinical_notes    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ------------------------------------------------------------------------------------------------------------- 2
CREATE OR REPLACE VIEW v_latest_lab_results AS
SELECT DISTINCT ON (r.patient_id, r.test_type)
       r.patient_id,
       r.test_type,
       t.display_name_tr,
       r.value,
       r.unit,
       r.taken_at,
       t.target_min,
       t.target_max,
       CASE WHEN r.unit IS DISTINCT FROM t.default_unit THEN NULL
            WHEN t.target_min IS NULL AND t.target_max IS NULL THEN NULL
            ELSE (t.target_min IS NOT NULL AND r.value < t.target_min)
              OR (t.target_max IS NOT NULL AND r.value > t.target_max)
       END AS out_of_target
FROM lab_results r
JOIN lab_test_types t ON t.code = r.test_type
ORDER BY r.patient_id, r.test_type, r.taken_at DESC, r.id DESC;
COMMENT ON VIEW v_latest_lab_results IS 'Most recent lab result per patient and test type, with the catalogue target range; out_of_target is NULL when the test has no target or the result is in another unit than the catalogue''s.';
COMMENT ON COLUMN v_latest_lab_results.out_of_target IS 'Compared with the catalogue''s general adult target, not the patient''s own target (treatment_plans.target_hba1c_pct). NULL when the test has no target or the stored unit differs from lab_test_types.default_unit.';

-- ------------------------------------------------------------------------------------------------------------- 3
ALTER TABLE screenings
    ADD COLUMN client_uuid uuid,
    ADD COLUMN deleted_at  timestamptz;
CREATE UNIQUE INDEX ux_screenings_client_uuid ON screenings (patient_id, client_uuid) WHERE client_uuid IS NOT NULL;

ALTER TABLE patient_conditions
    ADD COLUMN client_uuid uuid,
    ADD COLUMN deleted_at  timestamptz,
    ADD COLUMN source      varchar(20) NOT NULL DEFAULT 'MANUAL' CHECK (source IN ('MANUAL', 'CLINICIAN'));
CREATE UNIQUE INDEX ux_patient_conditions_client_uuid ON patient_conditions (patient_id, client_uuid) WHERE client_uuid IS NOT NULL;

COMMENT ON COLUMN screenings.deleted_at IS 'Soft delete (mobile sync); deleted rows are ignored by the clinical summary.';
COMMENT ON COLUMN patient_conditions.deleted_at IS 'Soft delete (mobile sync); deleted rows are ignored by the clinical summary.';
COMMENT ON COLUMN patient_conditions.source IS 'Kaydı kim girdi: hasta (MANUAL) veya doktor (CLINICIAN).';

CREATE OR REPLACE VIEW v_patient_clinical_summary AS
SELECT p.user_id AS patient_id,
       bp.systolic_mmhg  AS last_systolic_mmhg,
       bp.diastolic_mmhg AS last_diastolic_mmhg,
       bp.measured_at    AS last_bp_at,
       w.weight_kg       AS last_weight_kg,
       w.measured_at     AS last_weight_at,
       CASE WHEN COALESCE(w.weight_kg, p.weight_kg) / NULLIF((p.height_cm / 100.0) * (p.height_cm / 100.0), 0) <= 999.9
            THEN round(COALESCE(w.weight_kg, p.weight_kg) / NULLIF((p.height_cm / 100.0) * (p.height_cm / 100.0), 0), 1)::numeric(4,1)
       END AS bmi,
       (SELECT count(*)::int
          FROM (SELECT DISTINCT ON (s.screening_type) s.next_due_on
                  FROM screenings s
                 WHERE s.patient_id = p.user_id AND s.deleted_at IS NULL
                 ORDER BY s.screening_type, s.performed_on DESC, s.id DESC) ls
         WHERE ls.next_due_on < current_date) AS overdue_screenings,
       ev.occurred_at    AS last_serious_event_at,
       ev.event_type     AS last_serious_event_type,
       (SELECT count(*)::int FROM patient_conditions c
         WHERE c.patient_id = p.user_id AND c.status = 'ACTIVE' AND c.deleted_at IS NULL) AS active_conditions,
       n.next_visit_date
FROM patient_profiles p
LEFT JOIN LATERAL (SELECT v.systolic_mmhg, v.diastolic_mmhg, v.measured_at FROM vital_signs v
                    WHERE v.patient_id = p.user_id AND v.deleted_at IS NULL AND v.systolic_mmhg IS NOT NULL
                    ORDER BY v.measured_at DESC, v.id DESC LIMIT 1) bp ON true
LEFT JOIN LATERAL (SELECT v.weight_kg, v.measured_at FROM vital_signs v
                    WHERE v.patient_id = p.user_id AND v.deleted_at IS NULL AND v.weight_kg IS NOT NULL
                    ORDER BY v.measured_at DESC, v.id DESC LIMIT 1) w ON true
LEFT JOIN LATERAL (SELECT e.occurred_at, e.event_type FROM clinical_events e
                    WHERE e.patient_id = p.user_id AND e.deleted_at IS NULL
                    ORDER BY e.occurred_at DESC, e.id DESC LIMIT 1) ev ON true
LEFT JOIN LATERAL (SELECT cn.next_visit_date FROM clinical_notes cn
                    WHERE cn.patient_id = p.user_id
                    ORDER BY cn.visit_date DESC, cn.id DESC LIMIT 1) n ON true;
COMMENT ON VIEW v_patient_clinical_summary IS 'One row per patient: last blood pressure and weight, BMI (latest vitals weight, else profile weight, with profile height), overdue screenings (latest per type), last serious event, active conditions and the next planned visit from the latest clinical note. Soft-deleted rows are ignored.';

-- ------------------------------------------------------------------------------------------------------------- 4
COMMENT ON COLUMN v_glucose_metrics_14d.gmi_pct IS 'GMI (%) = 3.31 + 0.02392 x mean. Only meaningful with enough data: normally about 14 days of CGM. Check readings and days_with_data before showing it.';
COMMENT ON COLUMN v_glucose_metrics_14d.cv_pct IS 'Variability: standard deviation / mean (%). Only meaningful with enough data (see readings and days_with_data); the usual target is 36 % or lower.';

-- ------------------------------------------------------------------------------------------------------------- 5
-- Same guard as afterMigrate__revoke_app_access_to_flyway_history.sql: only when the role exists.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'diamate_app') THEN
        REVOKE INSERT, UPDATE, DELETE ON lab_test_types FROM diamate_app;
    END IF;
END
$$;
