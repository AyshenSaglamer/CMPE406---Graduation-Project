package com.diamate.backend.repository;

import java.math.BigDecimal;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.Collection;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Repository;

/**
 * Who may see which patient, and the data shown to them. Uses plain SQL (not JPA) because it reads a
 * database function (fn_can_access) and a view (v_patient_overview), which are not entities.
 * The access rule lives in ONE place, the database function, as recommended in Database/docs/BACKEND_NOTES.md.
 */
@Repository
public class PatientAccessRepository {

    private final NamedParameterJdbcTemplate jdbc;

    public PatientAccessRepository(NamedParameterJdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /**
     * True if the viewer is the patient, or has an ACTIVE, not expired care relationship with the patient that
     * grants this permission (glucose, meals, medications, activity, ...; see PatientDataType), and both accounts are
     * active (the patient's since V8). ADMIN has no implicit access (by design).
     */
    public boolean canAccess(long viewerId, long patientId, String permission) {
        Boolean allowed = jdbc.queryForObject(
                "SELECT fn_can_access(:viewer, :patient, :permission)",
                new MapSqlParameterSource()
                        .addValue("viewer", viewerId)
                        .addValue("patient", patientId)
                        .addValue("permission", permission),
                Boolean.class);
        return Boolean.TRUE.equals(allowed);
    }

    /** True if the account has a patient profile (only PATIENT accounts do; clinical rows reference it). */
    public boolean hasPatientProfile(long userId) {
        Boolean exists = jdbc.queryForObject("SELECT EXISTS (SELECT 1 FROM patient_profiles WHERE user_id = :user)",
                Map.of("user", userId), Boolean.class);
        return Boolean.TRUE.equals(exists);
    }

    /** Which of these permissions the viewer has for the patient (same rule as canAccess), in one query. */
    public Set<String> grantedPermissions(long viewerId, long patientId, Collection<String> permissions) {
        return new HashSet<>(jdbc.queryForList(
                "SELECT p FROM unnest(CAST(:permissions AS text[])) AS p WHERE fn_can_access(:viewer, :patient, p)",
                new MapSqlParameterSource()
                        .addValue("viewer", viewerId)
                        .addValue("patient", patientId)
                        .addValue("permissions", permissions.toArray(String[]::new)),
                String.class));
    }

    public Optional<PatientOverviewRow> findOverview(long patientId) {
        List<PatientOverviewRow> rows = jdbc.query("""
                SELECT patient_id, first_name, last_name, gender, age_years, diabetes_type, therapy_type,
                       target_min_mgdl, target_max_mgdl, last_glucose_mgdl, last_glucose_at, open_alerts
                FROM v_patient_overview
                WHERE patient_id = :patient
                """,
                Map.of("patient", patientId),
                (rs, i) -> new PatientOverviewRow(
                        rs.getLong("patient_id"),
                        rs.getString("first_name"),
                        rs.getString("last_name"),
                        rs.getString("gender"),
                        nullableInt(rs, "age_years"),
                        rs.getString("diabetes_type"),
                        rs.getString("therapy_type"),
                        rs.getInt("target_min_mgdl"),
                        rs.getInt("target_max_mgdl"),
                        nullableInt(rs, "last_glucose_mgdl"),
                        instant(rs, "last_glucose_at"),
                        rs.getLong("open_alerts")));
        return rows.stream().findFirst();
    }

    /**
     * True if the clinician is on the patient's care team: an ACTIVE, not expired relationship, both accounts active,
     * and the member is a CLINICIAN. No data permission is needed: the patient chose this doctor by inviting them.
     */
    public boolean isCareTeamClinician(long clinicianId, long patientId) {
        Boolean member = jdbc.queryForObject("""
                SELECT EXISTS (
                    SELECT 1
                    FROM care_relationships r
                    JOIN users p ON p.id = r.patient_id AND p.is_active
                    JOIN users m ON m.id = r.member_id AND m.is_active AND m.role = 'CLINICIAN'
                    WHERE r.patient_id = :patient
                      AND r.member_id = :member
                      AND r.status = 'ACTIVE'
                      AND (r.expires_at IS NULL OR r.expires_at > now())
                )
                """,
                Map.of("patient", patientId, "member", clinicianId),
                Boolean.class);
        return Boolean.TRUE.equals(member);
    }

    /** Patients the member (clinician or caregiver) currently has an ACTIVE, not expired relationship with. */
    public List<CareTeamPatientRow> findActivePatientsOf(long memberId) {
        return jdbc.query("""
                SELECT u.id AS patient_id, u.first_name, u.last_name,
                       r.can_view_glucose, r.can_view_meals, r.can_view_medications, r.can_view_activity,
                       r.can_view_reports, r.can_receive_alerts, r.can_add_recommendations, r.manages_patient
                FROM care_relationships r
                JOIN users u ON u.id = r.patient_id
                WHERE r.member_id = :member
                  AND r.status = 'ACTIVE'
                  AND (r.expires_at IS NULL OR r.expires_at > now())
                  AND u.is_active
                ORDER BY u.last_name, u.first_name, u.id
                """,
                Map.of("member", memberId),
                (rs, i) -> new CareTeamPatientRow(
                        rs.getLong("patient_id"),
                        rs.getString("first_name"),
                        rs.getString("last_name"),
                        rs.getBoolean("can_view_glucose"),
                        rs.getBoolean("can_view_meals"),
                        rs.getBoolean("can_view_medications"),
                        rs.getBoolean("can_view_activity"),
                        rs.getBoolean("can_view_reports"),
                        rs.getBoolean("can_receive_alerts"),
                        rs.getBoolean("can_add_recommendations"),
                        rs.getBoolean("manages_patient")));
    }

    /**
     * The member's patients (same rule as findActivePatientsOf) with the numbers of the doctor panel's patient list:
     * latest glucose and the glucose statistics of [from, to) (fn_glucose_stats: time in / below / above the
     * patient's target range) only where fn_can_access allows 'glucose', the open alert count only where it allows
     * 'alerts'. Without that permission the fields are null. One query for the whole list.
     */
    public List<CareTeamSummaryRow> findCareTeamSummaries(long memberId, Instant from, Instant to) {
        return jdbc.query("""
                WITH mine AS (
                    SELECT u.id AS patient_id, u.first_name, u.last_name, r.manages_patient,
                           p.diabetes_type, p.target_min_mgdl, p.target_max_mgdl,
                           fn_can_access(:member, u.id, 'glucose') AS can_glucose,
                           fn_can_access(:member, u.id, 'alerts') AS can_alerts
                    FROM care_relationships r
                    JOIN users u ON u.id = r.patient_id
                    JOIN patient_profiles p ON p.user_id = u.id
                    WHERE r.member_id = :member
                      AND r.status = 'ACTIVE'
                      AND (r.expires_at IS NULL OR r.expires_at > now())
                      AND u.is_active
                )
                SELECT m.*,
                       lg.glucose_value AS last_glucose_mgdl, lg.measurement_time AS last_glucose_at,
                       st.n_readings, st.mean_mgdl, st.tir_pct, st.tbr_pct, st.tar_pct,
                       CASE WHEN m.can_alerts THEN (SELECT count(*) FROM alerts a
                                                    WHERE a.patient_id = m.patient_id AND a.status = 'OPEN')
                       END AS open_alerts
                FROM mine m
                LEFT JOIN LATERAL (SELECT g.glucose_value, g.measurement_time
                                   FROM glucose_logs g
                                   WHERE m.can_glucose AND g.patient_id = m.patient_id AND g.deleted_at IS NULL
                                   ORDER BY g.measurement_time DESC LIMIT 1) lg ON true
                LEFT JOIN LATERAL fn_glucose_stats(m.patient_id, :from, :to) st ON m.can_glucose
                ORDER BY m.last_name, m.first_name, m.patient_id
                """,
                new MapSqlParameterSource()
                        .addValue("member", memberId)
                        .addValue("from", OffsetDateTime.ofInstant(from, ZoneOffset.UTC))
                        .addValue("to", OffsetDateTime.ofInstant(to, ZoneOffset.UTC)),
                (rs, i) -> {
                    boolean canGlucose = rs.getBoolean("can_glucose");
                    long readings = rs.getLong("n_readings"); // 0 without permission (no stats row) or readings
                    return new CareTeamSummaryRow(
                            rs.getLong("patient_id"),
                            rs.getString("first_name"),
                            rs.getString("last_name"),
                            rs.getBoolean("manages_patient"),
                            rs.getString("diabetes_type"),
                            rs.getInt("target_min_mgdl"),
                            rs.getInt("target_max_mgdl"),
                            canGlucose,
                            rs.getBoolean("can_alerts"),
                            nullableInt(rs, "last_glucose_mgdl"),
                            instant(rs, "last_glucose_at"),
                            canGlucose ? (Long) readings : null,
                            nullableDouble(rs, "mean_mgdl"),
                            nullableDouble(rs, "tir_pct"),
                            nullableDouble(rs, "tbr_pct"),
                            nullableDouble(rs, "tar_pct"),
                            nullableLong(rs, "open_alerts"));
                });
    }

    private static Long nullableLong(ResultSet rs, String column) throws SQLException {
        long value = rs.getLong(column);
        return rs.wasNull() ? null : value;
    }

    private static Double nullableDouble(ResultSet rs, String column) throws SQLException {
        BigDecimal value = rs.getBigDecimal(column);
        return value == null ? null : value.doubleValue();
    }

    private static Integer nullableInt(ResultSet rs, String column) throws SQLException {
        int value = rs.getInt(column);
        return rs.wasNull() ? null : value;
    }

    private static Instant instant(ResultSet rs, String column) throws SQLException {
        Timestamp value = rs.getTimestamp(column);
        return value == null ? null : value.toInstant();
    }

    public record PatientOverviewRow(long patientId, String firstName, String lastName, String gender,
            Integer ageYears, String diabetesType, String therapyType, int targetMinMgdl, int targetMaxMgdl,
            Integer lastGlucoseMgdl, Instant lastGlucoseAt, long openAlerts) {
    }

    /** readings, meanMgdl and the percentages are null without the glucose permission; openAlerts without alerts. */
    public record CareTeamSummaryRow(long patientId, String firstName, String lastName, boolean managed,
            String diabetesType, int targetMinMgdl, int targetMaxMgdl, boolean canViewGlucose,
            boolean canReceiveAlerts, Integer lastGlucoseMgdl, Instant lastGlucoseAt, Long readings,
            Double meanMgdl, Double timeInRangePct, Double timeBelowRangePct, Double timeAboveRangePct,
            Long openAlerts) {
    }

    public record CareTeamPatientRow(long patientId, String firstName, String lastName,
            boolean canViewGlucose, boolean canViewMeals, boolean canViewMedications, boolean canViewActivity,
            boolean canViewReports, boolean canReceiveAlerts, boolean canAddRecommendations, boolean managed) {
    }
}
