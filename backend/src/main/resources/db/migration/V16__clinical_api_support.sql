-- Clinical API support: soft delete and offline-sync ids for lab results, soft delete for visit notes.
-- lab_results already has trg_lab_results_updated (created for every updated_at table in the baseline schema).

ALTER TABLE lab_results
    ADD COLUMN client_uuid uuid,
    ADD COLUMN deleted_at  timestamptz;
CREATE UNIQUE INDEX ux_lab_results_client_uuid ON lab_results (patient_id, client_uuid) WHERE client_uuid IS NOT NULL;
COMMENT ON COLUMN lab_results.deleted_at IS 'Soft delete (mobile sync); deleted rows are ignored by v_latest_lab_results.';

ALTER TABLE clinical_notes
    ADD COLUMN deleted_at timestamptz;
COMMENT ON COLUMN clinical_notes.deleted_at IS 'Soft delete; deleted notes are ignored by the clinical summary.';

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
WHERE r.deleted_at IS NULL
ORDER BY r.patient_id, r.test_type, r.taken_at DESC, r.id DESC;
COMMENT ON VIEW v_latest_lab_results IS 'Most recent lab result per patient and test type, with the catalogue target range; out_of_target is NULL when the test has no target or the result is in another unit than the catalogue''s. Soft-deleted results are ignored.';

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
                    WHERE cn.patient_id = p.user_id AND cn.deleted_at IS NULL
                    ORDER BY cn.visit_date DESC, cn.id DESC LIMIT 1) n ON true;
COMMENT ON VIEW v_patient_clinical_summary IS 'One row per patient: last blood pressure and weight, BMI (latest vitals weight, else profile weight, with profile height), overdue screenings (latest per type), last serious event, active conditions and the next planned visit from the latest clinical note. Soft-deleted rows are ignored.';
