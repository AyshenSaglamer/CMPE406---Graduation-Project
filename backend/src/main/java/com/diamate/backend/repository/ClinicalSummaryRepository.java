package com.diamate.backend.repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.response.ClinicalSummaryResponse;
import com.diamate.backend.api.dto.response.GlucoseMetricsResponse;
import com.diamate.backend.api.dto.response.LatestLabResponse;

/** Read-only access to the clinical views (V14, V15, V16). Columns are read by name. */
@Repository
public class ClinicalSummaryRepository {

    private final NamedParameterJdbcTemplate jdbc;

    public ClinicalSummaryRepository(NamedParameterJdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** Empty when the patient has no reading in the last 14 days (the view has no row then). */
    @Transactional(readOnly = true)
    public Optional<GlucoseMetricsResponse> findGlucoseMetrics(long patientId) {
        return jdbc.query("SELECT * FROM v_glucose_metrics_14d WHERE patient_id = :patientId",
                new MapSqlParameterSource("patientId", patientId), (rs, i) -> new GlucoseMetricsResponse(
                        rs.getInt("readings"), rs.getInt("days_with_data"), rs.getBigDecimal("mean_mgdl"),
                        rs.getBigDecimal("sd_mgdl"), rs.getBigDecimal("cv_pct"), rs.getBigDecimal("gmi_pct"),
                        rs.getBigDecimal("pct_below_54"), rs.getBigDecimal("pct_below_70"),
                        rs.getBigDecimal("pct_in_range_70_180"), rs.getBigDecimal("pct_above_180"),
                        rs.getBigDecimal("pct_above_250")))
                .stream().findFirst();
    }

    @Transactional(readOnly = true)
    public List<LatestLabResponse> findLatestLabs(long patientId) {
        return jdbc.query("SELECT * FROM v_latest_lab_results WHERE patient_id = :patientId ORDER BY test_type",
                new MapSqlParameterSource("patientId", patientId), (rs, i) -> new LatestLabResponse(
                        rs.getString("test_type"), rs.getString("display_name_tr"), rs.getBigDecimal("value"),
                        rs.getString("unit"), rs.getObject("taken_at", java.time.OffsetDateTime.class).toInstant(),
                        rs.getBigDecimal("target_min"), rs.getBigDecimal("target_max"),
                        nullableBoolean(rs, "out_of_target")));
    }

    /** The view has a row for every patient profile; empty only for an id without one. */
    @Transactional(readOnly = true)
    public Optional<ClinicalSummaryResponse> findSummary(long patientId) {
        return jdbc.query("SELECT * FROM v_patient_clinical_summary WHERE patient_id = :patientId",
                new MapSqlParameterSource("patientId", patientId), (rs, i) -> new ClinicalSummaryResponse(
                        nullableInt(rs, "last_systolic_mmhg"), nullableInt(rs, "last_diastolic_mmhg"),
                        instant(rs, "last_bp_at"), rs.getBigDecimal("last_weight_kg"), instant(rs, "last_weight_at"),
                        rs.getBigDecimal("bmi"), nullableInt(rs, "overdue_screenings"),
                        instant(rs, "last_serious_event_at"), rs.getString("last_serious_event_type"),
                        nullableInt(rs, "active_conditions"), rs.getObject("next_visit_date", LocalDate.class)))
                .stream().findFirst();
    }

    private static Integer nullableInt(ResultSet rs, String column) throws SQLException {
        int value = rs.getInt(column);
        return rs.wasNull() ? null : value;
    }

    private static Boolean nullableBoolean(ResultSet rs, String column) throws SQLException {
        boolean value = rs.getBoolean(column);
        return rs.wasNull() ? null : value;
    }

    private static java.time.Instant instant(ResultSet rs, String column) throws SQLException {
        java.time.OffsetDateTime value = rs.getObject(column, java.time.OffsetDateTime.class);
        return value == null ? null : value.toInstant();
    }
}
