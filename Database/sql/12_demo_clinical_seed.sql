-- =====================================================================================================================
-- DiaMate: demo clinical follow-up data.   Safe to skip: the application works without it.
--
-- Run AFTER the backend has applied the Flyway migrations (V14 creates the tables used here), on a database that already
-- holds the demo accounts of 09_demo_seed.sql:   psql -d diamate -f 12_demo_clinical_seed.sql
-- (it is not part of run_all.sql, because the V14 tables do not exist at that point).
--
-- For the demo patients patient01..patient08@diamate.example it adds
--   * 3 blood pressure / weight readings in the last 90 days (some above 130/80)
--   * one lipid + kidney panel (LDL, HDL, TRIGLYCERIDES, TOTAL_CHOLESTEROL, CREATININE, EGFR, UACR); patients 04, 07, 08 are
--     out of target
--   * EYE_RETINOPATHY and FOOT_EXAM screenings (patient04's foot exam is overdue)
--   * one SEVERE_HYPOGLYCEMIA event (patient01) and HYPERTENSION for patients 04, 07, 08
--   * one visit note per patient, written by the clinician with an ACTIVE care relationship to that patient (dr.diabetes
--     if none); the CLINICIAN lab rows and screenings name the same clinician; next visit in 1-3 months
--   * 4 glucose readings a day for the last 14 days (notes 'demo entry'), so v_glucose_metrics_14d has rows: patient01
--     good control, patient02 frequent lows, patient03 mostly high, the others in between
--   * insulin settings on the active treatment plan of the PUMP patients (patient01..05); the plan's notes get
--     ' (demo insulin settings)' appended, in the same guarded UPDATE, so it happens once
-- Every row is marked 'demo entry' (notes) or, for clinical_notes, starts with 'Demo visit'. Dates are relative to now().
--
-- Idempotent: every block skips a patient that already has its demo rows, so a second run inserts and updates nothing.
-- Demo accounts that are missing from the database are skipped.
-- =====================================================================================================================
\set ON_ERROR_STOP on

BEGIN;

-- demo patients that exist, with their number 1..8
-- clinician_id: the clinician with an ACTIVE care relationship to the patient (09_demo_seed.sql), else dr.diabetes
CREATE TEMP TABLE demo_clin (idx int PRIMARY KEY, patient_id bigint NOT NULL, weight_kg numeric, clinician_id bigint) ON COMMIT DROP;
INSERT INTO demo_clin
SELECT substring(u.email FROM 'patient0([1-8])@')::int, u.id, pp.weight_kg,
       COALESCE((SELECT cr.member_id FROM care_relationships cr
                   JOIN clinician_profiles cl ON cl.user_id = cr.member_id
                  WHERE cr.patient_id = u.id AND cr.member_role = 'CLINICIAN' AND cr.status = 'ACTIVE'
                  ORDER BY cr.id LIMIT 1),
                (SELECT x.id FROM users x JOIN clinician_profiles cl ON cl.user_id = x.id
                  WHERE x.email = 'dr.diabetes@diamate.example'))
FROM users u
JOIN patient_profiles pp ON pp.user_id = u.id
WHERE u.email ~ '^patient0[1-8]@diamate\.example$';

-- ------------------------------------------------------------------------------------ blood pressure, heart rate, weight
INSERT INTO vital_signs (patient_id, measured_at, systolic_mmhg, diastolic_mmhg, heart_rate_bpm, weight_kg, waist_cm, source, entered_by, notes)
SELECT d.patient_id,
       date_trunc('hour', now()) - k.ago,
       112 + (d.idx * 9) % 34 + k.n * 3,
       70 + (d.idx * 5) % 16 + k.n,
       62 + (d.idx * 4 + k.n * 3) % 20,
       round(COALESCE(d.weight_kg, 75) + (k.n - 3) * 0.4, 1),
       round(80 + d.idx * 2.5, 1),
       'MANUAL', d.patient_id, 'demo entry'
FROM demo_clin d
CROSS JOIN (VALUES (1, interval '80 days'), (2, interval '40 days'), (3, interval '5 days')) k(n, ago)
WHERE NOT EXISTS (SELECT 1 FROM vital_signs v WHERE v.patient_id = d.patient_id AND v.notes = 'demo entry');

-- ------------------------------------------------------------------------------------------- lipid and kidney panel
-- unit comes from the catalogue; patients 04 (lipids), 07 (LDL, HDL) and 08 (kidney) are out of target
INSERT INTO lab_results (patient_id, test_type, value, unit, taken_at, source, entered_by, notes)
SELECT d.patient_id, t.code,
       CASE t.code
            WHEN 'LDL'               THEN CASE WHEN d.idx = 4 THEN 142 WHEN d.idx = 7 THEN 128 ELSE 70 + d.idx * 3 END
            WHEN 'HDL'               THEN CASE WHEN d.idx = 7 THEN 36 ELSE 48 + d.idx END
            WHEN 'TRIGLYCERIDES'     THEN CASE WHEN d.idx = 4 THEN 215 ELSE 95 + d.idx * 5 END
            WHEN 'TOTAL_CHOLESTEROL' THEN CASE WHEN d.idx IN (4, 7) THEN 238 ELSE 165 + d.idx * 3 END
            WHEN 'CREATININE'        THEN CASE WHEN d.idx = 8 THEN 1.5 ELSE 0.8 + d.idx * 0.02 END
            WHEN 'EGFR'              THEN CASE WHEN d.idx = 8 THEN 54 ELSE 100 - d.idx * 2 END
            WHEN 'UACR'              THEN CASE WHEN d.idx = 8 THEN 85 ELSE 8 + d.idx END
       END,
       t.default_unit, now() - interval '20 days', 'CLINICIAN', d.clinician_id, 'demo entry'
FROM demo_clin d
JOIN lab_test_types t ON t.code IN ('LDL', 'HDL', 'TRIGLYCERIDES', 'TOTAL_CHOLESTEROL', 'CREATININE', 'EGFR', 'UACR')
WHERE NOT EXISTS (SELECT 1 FROM lab_results l
                  WHERE l.patient_id = d.patient_id AND l.notes = 'demo entry' AND l.test_type = t.code);

-- ------------------------------------------------------------------------------------------------------- screenings
-- eye exam about 6 months ago (due in a year); foot exam 4 months ago, except patient04 whose foot exam was 400 days ago
-- and is overdue since 35 days
INSERT INTO screenings (patient_id, screening_type, performed_on, result, findings, next_due_on, performed_by_name, source, entered_by, notes)
SELECT d.patient_id, s.screening_type, s.performed_on, s.result, s.findings, s.performed_on + 365,
       s.performer, 'CLINICIAN', d.clinician_id, 'demo entry'
FROM demo_clin d
CROSS JOIN LATERAL (VALUES
    ('EYE_RETINOPATHY',
     current_date - 180,
     CASE WHEN d.idx = 8 THEN 'NEEDS_FOLLOW_UP' ELSE 'NORMAL' END,
     CASE WHEN d.idx = 8 THEN 'Mild non-proliferative changes; repeat dilated exam' ELSE 'No retinopathy' END,
     'Demo Eye Clinic'),
    ('FOOT_EXAM',
     current_date - CASE WHEN d.idx = 4 THEN 400 ELSE 120 END,
     'NORMAL',
     'Monofilament sensation intact, pulses present',
     'Demo Diabetes Clinic')
) s(screening_type, performed_on, result, findings, performer)
WHERE NOT EXISTS (SELECT 1 FROM screenings x
                  WHERE x.patient_id = d.patient_id AND x.notes = 'demo entry' AND x.screening_type = s.screening_type);

-- --------------------------------------------------------------------------------------------------- clinical events
INSERT INTO clinical_events (patient_id, event_type, occurred_at, ended_at, required_assistance, glucose_value_mgdl, notes, source, entered_by)
SELECT d.patient_id, 'SEVERE_HYPOGLYCEMIA', date_trunc('hour', now()) - interval '25 days',
       date_trunc('hour', now()) - interval '25 days' + interval '40 minutes', true, 38, 'demo entry', 'MANUAL', d.patient_id
FROM demo_clin d
WHERE d.idx = 1
  AND NOT EXISTS (SELECT 1 FROM clinical_events e WHERE e.patient_id = d.patient_id AND e.notes = 'demo entry');

-- ------------------------------------------------------------------------------------------------------- conditions
INSERT INTO patient_conditions (patient_id, kind, condition_code, name, status, since_date, notes, entered_by)
SELECT d.patient_id, 'COMORBIDITY', 'HYPERTENSION', 'Hypertension', 'ACTIVE', current_date - (d.idx * 200), 'demo entry', d.clinician_id
FROM demo_clin d
WHERE d.idx IN (4, 7, 8)
  AND NOT EXISTS (SELECT 1 FROM patient_conditions x WHERE x.patient_id = d.patient_id AND x.notes = 'demo entry');

-- ----------------------------------------------------------------------------------------------------- visit notes
-- next visit 30-89 days from today
INSERT INTO clinical_notes (patient_id, clinician_id, visit_date, note_type, note, next_visit_date)
SELECT d.patient_id, d.clinician_id, current_date - (5 + d.idx * 3),
       CASE d.idx % 3 WHEN 0 THEN 'IN_PERSON' WHEN 1 THEN 'REMOTE_REVIEW' ELSE 'PHONE' END,
       'Demo visit note: glucose data, blood pressure and lab results reviewed with the patient; plan unchanged, continue current therapy.',
       current_date + 30 + (d.idx * 10) % 60
FROM demo_clin d
WHERE d.clinician_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clinical_notes n WHERE n.patient_id = d.patient_id AND n.note LIKE 'Demo visit note:%');

-- ------------------------------------------------------------------------- recent glucose (for v_glucose_metrics_14d)
-- 4 readings a day for the last 14 days. patient01 good control (most readings in 70-180), patient02 frequent lows,
-- patient03 mostly high, the others in between. Skipped for a patient that already has recent 'demo entry' readings.
INSERT INTO glucose_logs (patient_id, glucose_value, measurement_time, meal_context, source, notes)
SELECT d.patient_id,
       GREATEST(10, LEAST(600, CASE d.idx
            WHEN 1 THEN 70 + r.v * 1.2
            WHEN 2 THEN CASE WHEN r.v < 25 THEN 45 + r.v ELSE 80 + (r.v - 25) * 1.4 END
            WHEN 3 THEN 150 + r.v * 2.0
            ELSE 80 + r.v * 1.6
       END))::int,
       now() - make_interval(days => g.day) - make_interval(hours => 5 * s.slot),
       (ARRAY['FASTING', 'BEFORE_MEAL', 'AFTER_MEAL', 'BEDTIME'])[s.slot + 1],
       'MANUAL', 'demo entry'
FROM demo_clin d
CROSS JOIN generate_series(0, 13) g(day)
CROSS JOIN generate_series(0, 3) s(slot)
CROSS JOIN LATERAL (SELECT ((g.day * 37 + s.slot * 53 + d.idx * 11) % 100) AS v) r
WHERE NOT EXISTS (SELECT 1 FROM glucose_logs x
                  WHERE x.patient_id = d.patient_id AND x.notes = 'demo entry'
                    AND x.measurement_time >= now() - interval '14 days');

-- ----------------------------------------------------------------------------- insulin settings for the PUMP patients
-- only plans that have no settings yet, so a second run changes nothing
UPDATE treatment_plans tp SET
    target_hba1c_pct               = 7.0,
    carb_ratio_g_per_unit          = 8 + d.idx % 5,
    correction_factor_mgdl_per_unit = 35 + d.idx * 3,
    basal_units_per_day            = 18 + d.idx * 1.5,
    notes                          = COALESCE(tp.notes, '') || ' (demo insulin settings)',
    updated_at                     = now()
FROM demo_clin d
JOIN patient_profiles pp ON pp.user_id = d.patient_id AND pp.therapy_type = 'PUMP'
WHERE tp.patient_id = d.patient_id AND tp.is_active
  AND tp.basal_units_per_day IS NULL AND tp.carb_ratio_g_per_unit IS NULL AND tp.correction_factor_mgdl_per_unit IS NULL;

COMMIT;
