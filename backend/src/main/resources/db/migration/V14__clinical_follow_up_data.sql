-- V14: clinical follow-up data (a catalogue of lab tests, with room for more clinical tables in later sections).
-- Written as V13 (with V14 -> V15 and V15 -> V16); renumbered on 7 December 2026 because the team repository's main
-- already had V13 (protein and fat in food_catalog). A database that applied the old numbers needs a reset or a
-- Flyway repair (see Database/README.md).
--
-- 1) lab_test_types: a catalogue of lab tests (code, names, category, default unit, target range). lab_results.test_type
--    now references it instead of a fixed CHECK list, so a new test is a catalogue row, not a schema change. Existing
--    lab_results rows keep working: their five old codes are in the catalogue.
--
-- (Sections 2-4 are appended by the following steps.)

-- ------------------------------------------------------------------------------------------------------------- 1
CREATE TABLE lab_test_types (
    code           varchar(40) PRIMARY KEY,
    display_name_tr varchar(100) NOT NULL,
    display_name_en varchar(100) NOT NULL,
    category       varchar(20) NOT NULL CHECK (category IN ('GLYCEMIC', 'LIPID', 'KIDNEY', 'LIVER', 'ELECTROLYTE',
                       'THYROID', 'VITAMIN', 'BLOOD', 'URINE', 'KETONE', 'DIAGNOSTIC', 'OTHER')),
    default_unit   varchar(20) NOT NULL,
    target_min     numeric(8,2),
    target_max     numeric(8,2),
    target_note    text,
    sort_order     smallint NOT NULL,
    CONSTRAINT ck_lab_test_types_target_range CHECK (target_min IS NULL OR target_max IS NULL OR target_min <= target_max)
);
COMMENT ON TABLE lab_test_types IS 'Catalogue of lab tests with a typical unit and an adult target range (a general guide; the lab''s own reference range and the clinician''s advice come first).';

INSERT INTO lab_test_types (code, display_name_tr, display_name_en, category, default_unit, target_min, target_max, target_note, sort_order) VALUES
    ('HBA1C',                  'HbA1c',                      'HbA1c',                    'GLYCEMIC',    '%',               NULL, 7,    NULL,                          10),
    ('FASTING_GLUCOSE',        'Açlık kan şekeri',           'Fasting glucose',          'GLYCEMIC',    'mg/dL',           80,   130,  NULL,                          20),
    ('POSTPRANDIAL_GLUCOSE_2H','Tokluk kan şekeri (2. saat)', 'Postprandial glucose (2 h)','GLYCEMIC',   'mg/dL',           NULL, 180,  NULL,                          30),
    ('C_PEPTIDE',              'C-peptid',                   'C-peptide',                'DIAGNOSTIC',  'ng/mL',           NULL, NULL, 'laboratuvar referans aralığı', 40),
    ('GAD_ANTIBODY',           'Anti-GAD antikoru',          'GAD antibody',             'DIAGNOSTIC',  'IU/mL',           NULL, NULL, 'laboratuvar referans aralığı', 50),
    ('LDL',                    'LDL kolesterol',             'LDL cholesterol',          'LIPID',       'mg/dL',           NULL, 100,  'yüksek riskte < 70',          60),
    ('HDL',                    'HDL kolesterol',             'HDL cholesterol',          'LIPID',       'mg/dL',           40,   NULL, 'kadında > 50',                70),
    ('TRIGLYCERIDES',          'Trigliserit',                'Triglycerides',            'LIPID',       'mg/dL',           NULL, 150,  NULL,                          80),
    ('TOTAL_CHOLESTEROL',      'Total kolesterol',           'Total cholesterol',        'LIPID',       'mg/dL',           NULL, 200,  NULL,                          90),
    ('CREATININE',             'Kreatinin',                  'Creatinine',               'KIDNEY',      'mg/dL',           NULL, NULL, 'laboratuvar referans aralığı', 100),
    ('EGFR',                   'eGFR',                       'eGFR',                     'KIDNEY',      'mL/min/1.73m²',   60,   NULL, 'ideal > 90',                  110),
    ('UACR',                   'İdrar albümin/kreatinin oranı','Urine albumin/creatinine ratio','KIDNEY','mg/g',           NULL, 30,   NULL,                          120),
    ('ALT',                    'ALT',                        'ALT',                      'LIVER',       'U/L',             NULL, NULL, 'laboratuvar referans aralığı', 130),
    ('AST',                    'AST',                        'AST',                      'LIVER',       'U/L',             NULL, NULL, 'laboratuvar referans aralığı', 140),
    ('SODIUM',                 'Sodyum',                     'Sodium',                   'ELECTROLYTE', 'mmol/L',          NULL, NULL, 'laboratuvar referans aralığı', 150),
    ('POTASSIUM',              'Potasyum',                   'Potassium',                'ELECTROLYTE', 'mmol/L',          NULL, NULL, 'laboratuvar referans aralığı', 160),
    ('TSH',                    'TSH',                        'TSH',                      'THYROID',     'mIU/L',           NULL, NULL, 'laboratuvar referans aralığı', 170),
    ('VITAMIN_B12',            'B12 vitamini',               'Vitamin B12',              'VITAMIN',     'pg/mL',           NULL, NULL, 'laboratuvar referans aralığı', 180),
    ('HEMOGLOBIN',             'Hemoglobin',                 'Hemoglobin',               'BLOOD',       'g/dL',            NULL, NULL, 'laboratuvar referans aralığı', 190),
    ('BLOOD_KETONE',           'Kan keton',                  'Blood ketone',             'KETONE',      'mmol/L',          NULL, 0.6,  NULL,                          200),
    ('URINE_GLUCOSE',          'İdrar glukoz',               'Urine glucose',            'URINE',       'mg/dL',           NULL, NULL, 'laboratuvar referans aralığı', 210),
    ('URINE_KETONE',           'İdrar keton',                'Urine ketone',             'KETONE',      'mg/dL',           NULL, NULL, 'laboratuvar referans aralığı', 220),
    ('OTHER',                  'Diğer',                      'Other',                    'OTHER',       '-',               NULL, NULL, 'laboratuvar referans aralığı', 900);

ALTER TABLE lab_results ALTER COLUMN test_type TYPE varchar(40);
ALTER TABLE lab_results
    DROP CONSTRAINT lab_results_test_type_check,
    ADD CONSTRAINT fk_lab_results_test_type FOREIGN KEY (test_type) REFERENCES lab_test_types (code);

COMMENT ON TABLE lab_results IS 'Laboratory values entered by the patient or a clinician; test_type references lab_test_types.';

-- ------------------------------------------------------------------------------------------------------------- 2
-- Clinical tables and new columns: vitals, screenings, clinical events, conditions, visit notes, profile and plan fields.

CREATE TABLE vital_signs (
    id             bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    patient_id     bigint NOT NULL REFERENCES patient_profiles (user_id) ON DELETE CASCADE,
    measured_at    timestamptz NOT NULL,
    systolic_mmhg  smallint CHECK (systolic_mmhg BETWEEN 50 AND 300),
    diastolic_mmhg smallint CHECK (diastolic_mmhg BETWEEN 30 AND 200),
    heart_rate_bpm smallint CHECK (heart_rate_bpm BETWEEN 20 AND 260),
    weight_kg      numeric(5,1) CHECK (weight_kg BETWEEN 2 AND 500),
    waist_cm       numeric(5,1) CHECK (waist_cm BETWEEN 20 AND 300),
    source         varchar(20) NOT NULL DEFAULT 'MANUAL' CHECK (source IN ('MANUAL', 'CLINICIAN', 'DEVICE')),
    entered_by     bigint REFERENCES users (id) ON DELETE SET NULL,
    notes          text,
    client_uuid    uuid,
    deleted_at     timestamptz,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_vitals_any CHECK (systolic_mmhg IS NOT NULL OR diastolic_mmhg IS NOT NULL OR heart_rate_bpm IS NOT NULL
                                    OR weight_kg IS NOT NULL OR waist_cm IS NOT NULL),
    CONSTRAINT ck_vitals_bp_pair CHECK ((systolic_mmhg IS NULL) = (diastolic_mmhg IS NULL)),
    CONSTRAINT ck_vitals_bp_order CHECK (systolic_mmhg > diastolic_mmhg)
);
CREATE INDEX ix_vital_signs_patient_time ON vital_signs (patient_id, measured_at DESC);
CREATE UNIQUE INDEX ux_vital_signs_client_uuid ON vital_signs (patient_id, client_uuid) WHERE client_uuid IS NOT NULL;
COMMENT ON TABLE vital_signs IS 'Blood pressure, heart rate, weight and waist measurements; BMI is not stored, it is computed from the profile height.';
COMMENT ON COLUMN vital_signs.systolic_mmhg IS 'Büyük tansiyon (sistolik), mmHg; diastolik ile birlikte girilir ve ondan büyük olmalıdır.';
COMMENT ON COLUMN vital_signs.diastolic_mmhg IS 'Küçük tansiyon (diastolik), mmHg.';
COMMENT ON COLUMN vital_signs.heart_rate_bpm IS 'Nabız, dakikadaki atım sayısı.';
COMMENT ON COLUMN vital_signs.weight_kg IS 'Vücut ağırlığı, kg.';
COMMENT ON COLUMN vital_signs.waist_cm IS 'Bel çevresi, cm.';

CREATE TABLE screenings (
    id                bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    patient_id        bigint NOT NULL REFERENCES patient_profiles (user_id) ON DELETE CASCADE,
    screening_type    varchar(30) NOT NULL CHECK (screening_type IN ('EYE_RETINOPATHY', 'FOOT_EXAM', 'NEUROPATHY',
                          'CARDIOVASCULAR', 'OTHER')),
    performed_on      date NOT NULL,
    result            varchar(20) NOT NULL CHECK (result IN ('NORMAL', 'ABNORMAL', 'NEEDS_FOLLOW_UP')),
    findings          text,
    next_due_on       date,
    performed_by_name varchar(100),
    source            varchar(20) NOT NULL DEFAULT 'MANUAL' CHECK (source IN ('MANUAL', 'CLINICIAN')),
    entered_by        bigint REFERENCES users (id) ON DELETE SET NULL,
    notes             text,
    created_at        timestamptz NOT NULL DEFAULT now(),
    updated_at        timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_screenings_due CHECK (next_due_on IS NULL OR next_due_on >= performed_on)
);
CREATE INDEX ix_screenings_patient_date ON screenings (patient_id, performed_on DESC);
COMMENT ON TABLE screenings IS 'Periodic complication screenings (eye, foot, nerve, cardiovascular) with the date the next one is due.';
COMMENT ON COLUMN screenings.screening_type IS 'Tarama türü: göz dibi (retinopati), ayak muayenesi, nöropati, kardiyovasküler.';
COMMENT ON COLUMN screenings.next_due_on IS 'Bir sonraki taramanın planlanan tarihi; geçmişse tarama gecikmiş sayılır.';
COMMENT ON COLUMN screenings.performed_by_name IS 'Taramayı yapan hekim veya kurumun adı (serbest metin).';

CREATE TABLE clinical_events (
    id                  bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    patient_id          bigint NOT NULL REFERENCES patient_profiles (user_id) ON DELETE CASCADE,
    event_type          varchar(30) NOT NULL CHECK (event_type IN ('SEVERE_HYPOGLYCEMIA', 'DKA', 'HHS', 'ER_VISIT',
                            'HOSPITALIZATION', 'OTHER')),
    occurred_at         timestamptz NOT NULL,
    ended_at            timestamptz,
    required_assistance boolean NOT NULL DEFAULT false,
    glucose_value_mgdl  integer CHECK (glucose_value_mgdl BETWEEN 10 AND 1500),
    hospital_name       varchar(150),
    notes               text,
    source              varchar(20) NOT NULL DEFAULT 'MANUAL' CHECK (source IN ('MANUAL', 'CLINICIAN')),
    entered_by          bigint REFERENCES users (id) ON DELETE SET NULL,
    client_uuid         uuid,
    deleted_at          timestamptz,
    created_at          timestamptz NOT NULL DEFAULT now(),
    updated_at          timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_clinical_events_end CHECK (ended_at IS NULL OR ended_at >= occurred_at)
);
CREATE INDEX ix_clinical_events_patient_time ON clinical_events (patient_id, occurred_at DESC);
CREATE UNIQUE INDEX ux_clinical_events_client_uuid ON clinical_events (patient_id, client_uuid) WHERE client_uuid IS NOT NULL;
COMMENT ON TABLE clinical_events IS 'Serious diabetes events: severe hypoglycemia, DKA, HHS, emergency visits and hospital stays.';
COMMENT ON COLUMN clinical_events.event_type IS 'Olay türü: ağır hipoglisemi, DKA (diyabetik ketoasidoz), HHS (hiperosmolar hiperglisemik durum), acil başvuru, yatış.';
COMMENT ON COLUMN clinical_events.required_assistance IS 'Başka birinin yardımına ihtiyaç duyuldu mu (ağır hipoglisemi tanımı).';
COMMENT ON COLUMN clinical_events.glucose_value_mgdl IS 'Olay sırasındaki kan şekeri, mg/dL (biliniyorsa).';

CREATE TABLE patient_conditions (
    id             bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    patient_id     bigint NOT NULL REFERENCES patient_profiles (user_id) ON DELETE CASCADE,
    kind           varchar(20) NOT NULL CHECK (kind IN ('COMORBIDITY', 'ALLERGY', 'FAMILY_HISTORY')),
    condition_code varchar(30) CHECK (condition_code IN ('HYPERTENSION', 'DYSLIPIDEMIA', 'CKD', 'CAD', 'HEART_FAILURE',
                       'STROKE', 'OBESITY', 'NAFLD', 'DEPRESSION', 'RETINOPATHY', 'NEUROPATHY', 'NEPHROPATHY',
                       'DIABETES', 'OTHER')),
    name           varchar(150) NOT NULL,
    status         varchar(20) NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'RESOLVED')),
    since_date     date,
    notes          text,
    entered_by     bigint REFERENCES users (id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ix_patient_conditions_patient ON patient_conditions (patient_id, created_at DESC);
COMMENT ON TABLE patient_conditions IS 'Comorbidities, allergies and family history; condition_code is optional (allergies have none).';
COMMENT ON COLUMN patient_conditions.kind IS 'Kayıt türü: eşlik eden hastalık, alerji veya aile öyküsü.';
COMMENT ON COLUMN patient_conditions.condition_code IS 'Standart hastalık kodu (hipertansiyon, KBH, KAH vb.); alerjide boş olabilir.';
COMMENT ON COLUMN patient_conditions.name IS 'Hastalığın veya alerjenin serbest metin adı.';

CREATE TABLE clinical_notes (
    id              bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    patient_id      bigint NOT NULL REFERENCES patient_profiles (user_id) ON DELETE CASCADE,
    clinician_id    bigint REFERENCES clinician_profiles (user_id) ON DELETE SET NULL,
    visit_date      date NOT NULL DEFAULT current_date,
    note_type       varchar(20) NOT NULL CHECK (note_type IN ('IN_PERSON', 'PHONE', 'REMOTE_REVIEW')),
    note            text NOT NULL,
    next_visit_date date,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_clinical_notes_next CHECK (next_visit_date IS NULL OR next_visit_date >= visit_date)
);
CREATE INDEX ix_clinical_notes_patient_date ON clinical_notes (patient_id, visit_date DESC);
COMMENT ON TABLE clinical_notes IS 'Visit notes written by the clinician; the patient can read their own.';
COMMENT ON COLUMN clinical_notes.note_type IS 'Görüşme şekli: yüz yüze, telefon veya uzaktan değerlendirme.';
COMMENT ON COLUMN clinical_notes.next_visit_date IS 'Planlanan bir sonraki kontrol tarihi.';

ALTER TABLE patient_profiles
    ADD COLUMN smoking_status varchar(20) CHECK (smoking_status IN ('NEVER', 'FORMER', 'CURRENT')),
    ADD COLUMN alcohol_use varchar(20) CHECK (alcohol_use IN ('NONE', 'OCCASIONAL', 'REGULAR')),
    ADD COLUMN hypoglycemia_unawareness boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN patient_profiles.smoking_status IS 'Sigara kullanımı: hiç içmemiş, bırakmış, halen içiyor.';
COMMENT ON COLUMN patient_profiles.alcohol_use IS 'Alkol kullanımı: yok, ara sıra, düzenli.';
COMMENT ON COLUMN patient_profiles.hypoglycemia_unawareness IS 'Hipoglisemi farkındalığı kaybı: düşük şekerin belirtilerini hissetmeme.';

ALTER TABLE treatment_plans
    ADD COLUMN target_hba1c_pct numeric(3,1) CHECK (target_hba1c_pct BETWEEN 5 AND 12),
    ADD COLUMN carb_ratio_g_per_unit numeric(5,1) CHECK (carb_ratio_g_per_unit BETWEEN 1 AND 150),
    ADD COLUMN correction_factor_mgdl_per_unit numeric(5,1) CHECK (correction_factor_mgdl_per_unit BETWEEN 5 AND 500),
    ADD COLUMN basal_units_per_day numeric(6,2) CHECK (basal_units_per_day BETWEEN 0 AND 300);
COMMENT ON COLUMN treatment_plans.target_hba1c_pct IS 'Hastaya özel HbA1c hedefi (%).';
COMMENT ON COLUMN treatment_plans.carb_ratio_g_per_unit IS '1 ünite insülinin karşıladığı karbonhidrat (g).';
COMMENT ON COLUMN treatment_plans.correction_factor_mgdl_per_unit IS '1 ünite insülinin düşürdüğü kan şekeri (mg/dL), düzeltme faktörü.';
COMMENT ON COLUMN treatment_plans.basal_units_per_day IS 'Günlük toplam bazal insülin dozu (ünite).';

-- ------------------------------------------------------------------------------------------------------------- 3
-- fn_can_access (V12 body) plus 'clinical_write': the patient's clinician with the reports permission, or the
-- managing caregiver, may record clinical follow-up data. Reading it uses the existing 'reports' permission.
CREATE OR REPLACE FUNCTION fn_can_access(p_viewer bigint, p_patient bigint, p_permission text DEFAULT 'glucose')
RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT p_viewer = p_patient
        OR EXISTS (
            SELECT 1
            FROM care_relationships r
            JOIN users m ON m.id = r.member_id AND m.is_active
            JOIN users p ON p.id = r.patient_id AND p.is_active
            WHERE r.patient_id = p_patient
              AND r.member_id  = p_viewer
              AND r.status = 'ACTIVE'
              AND (r.expires_at IS NULL OR r.expires_at > now())
              AND CASE lower(p_permission)
                      WHEN 'glucose'     THEN r.can_view_glucose     OR r.manages_patient
                      WHEN 'meals'       THEN r.can_view_meals       OR r.manages_patient
                      WHEN 'medications' THEN r.can_view_medications OR r.manages_patient
                      WHEN 'activity'    THEN r.can_view_activity    OR r.manages_patient
                      WHEN 'reports'     THEN r.can_view_reports     OR r.manages_patient
                      WHEN 'alerts'      THEN r.can_receive_alerts   OR r.manages_patient
                      WHEN 'recommend'   THEN r.can_add_recommendations
                      WHEN 'write'       THEN r.manages_patient
                      WHEN 'clinical_write' THEN r.manages_patient OR (r.member_role = 'CLINICIAN' AND r.can_view_reports)
                      ELSE false
                  END
        )
$$;

COMMENT ON FUNCTION fn_can_access IS 'Authorisation helper: patient itself, or clinician/caregiver with an ACTIVE, not expired care relationship that grants the permission, both accounts active. A managing caregiver (manages_patient) has every view permission and ''write''. ''clinical_write'' (clinical follow-up data): the managing caregiver, or a clinician who may view reports.';

-- ------------------------------------------------------------------------------------------------------------- 4
-- Views: 14-day glucose metrics (consensus limits), latest lab value per test, and a clinical summary per patient.
CREATE VIEW v_glucose_metrics_14d AS
WITH g AS (
    SELECT patient_id,
           count(*)                                   AS readings,
           count(DISTINCT measurement_time::date)     AS days_with_data,
           avg(glucose_value)                         AS mean_raw,
           stddev_samp(glucose_value)                 AS sd_raw,
           count(*) FILTER (WHERE glucose_value < 54)                       AS n_lt54,
           count(*) FILTER (WHERE glucose_value < 70)                       AS n_lt70,
           count(*) FILTER (WHERE glucose_value BETWEEN 70 AND 180)         AS n_in,
           count(*) FILTER (WHERE glucose_value > 180)                      AS n_gt180,
           count(*) FILTER (WHERE glucose_value > 250)                      AS n_gt250
    FROM glucose_logs
    WHERE measurement_time >= now() - interval '14 days' AND deleted_at IS NULL
    GROUP BY patient_id
)
SELECT patient_id,
       readings,
       days_with_data,
       round(mean_raw, 1)::numeric(6,1)                                  AS mean_mgdl,
       round(sd_raw, 1)::numeric(6,1)                                    AS sd_mgdl,
       round(100 * sd_raw / NULLIF(mean_raw, 0), 1)::numeric(5,1)        AS cv_pct,
       round(3.31 + 0.02392 * mean_raw, 1)::numeric(4,1)                 AS gmi_pct,
       round(100.0 * n_lt54  / readings, 1)::numeric(5,1)                AS pct_below_54,
       round(100.0 * n_lt70  / readings, 1)::numeric(5,1)                AS pct_below_70,
       round(100.0 * n_in    / readings, 1)::numeric(5,1)                AS pct_in_range_70_180,
       round(100.0 * n_gt180 / readings, 1)::numeric(5,1)                AS pct_above_180,
       round(100.0 * n_gt250 / readings, 1)::numeric(5,1)                AS pct_above_250
FROM g;
COMMENT ON VIEW v_glucose_metrics_14d IS 'Last 14 days of glucose readings with the international consensus limits (54, 70, 180, 250 mg/dL). Only patients with at least one reading have a row. GMI = 3.31 + 0.02392 x mean.';
COMMENT ON COLUMN v_glucose_metrics_14d.pct_below_54 IS 'ölçümlerin yüzdesi (CGM''de zamanın yüzdesine yakındır): 54 mg/dL altı (düzey 2 hipoglisemi).';
COMMENT ON COLUMN v_glucose_metrics_14d.pct_below_70 IS 'ölçümlerin yüzdesi (CGM''de zamanın yüzdesine yakındır): 70 mg/dL altı, 54 altı dahil.';
COMMENT ON COLUMN v_glucose_metrics_14d.pct_in_range_70_180 IS 'ölçümlerin yüzdesi (CGM''de zamanın yüzdesine yakındır): 70-180 mg/dL arası, uçlar dahil (hedef aralıkta).';
COMMENT ON COLUMN v_glucose_metrics_14d.pct_above_180 IS 'ölçümlerin yüzdesi (CGM''de zamanın yüzdesine yakındır): 180 mg/dL üstü, 250 üstü dahil.';
COMMENT ON COLUMN v_glucose_metrics_14d.pct_above_250 IS 'ölçümlerin yüzdesi (CGM''de zamanın yüzdesine yakındır): 250 mg/dL üstü (düzey 2 hiperglisemi).';

CREATE VIEW v_latest_lab_results AS
SELECT DISTINCT ON (r.patient_id, r.test_type)
       r.patient_id,
       r.test_type,
       t.display_name_tr,
       r.value,
       r.unit,
       r.taken_at,
       t.target_min,
       t.target_max,
       CASE WHEN t.target_min IS NULL AND t.target_max IS NULL THEN NULL
            ELSE (t.target_min IS NOT NULL AND r.value < t.target_min)
              OR (t.target_max IS NOT NULL AND r.value > t.target_max)
       END AS out_of_target
FROM lab_results r
JOIN lab_test_types t ON t.code = r.test_type
ORDER BY r.patient_id, r.test_type, r.taken_at DESC, r.id DESC;
COMMENT ON VIEW v_latest_lab_results IS 'Most recent lab result per patient and test type, with the catalogue target range; out_of_target is NULL when the test has no target.';

CREATE VIEW v_patient_clinical_summary AS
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
                 WHERE s.patient_id = p.user_id
                 ORDER BY s.screening_type, s.performed_on DESC, s.id DESC) ls
         WHERE ls.next_due_on < current_date) AS overdue_screenings,
       ev.occurred_at    AS last_serious_event_at,
       ev.event_type     AS last_serious_event_type,
       (SELECT count(*)::int FROM patient_conditions c
         WHERE c.patient_id = p.user_id AND c.status = 'ACTIVE') AS active_conditions,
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
COMMENT ON VIEW v_patient_clinical_summary IS 'One row per patient: last blood pressure and weight, BMI (latest vitals weight, else profile weight, with profile height), overdue screenings (latest per type), last serious event, active conditions and the next planned visit from the latest clinical note.';
