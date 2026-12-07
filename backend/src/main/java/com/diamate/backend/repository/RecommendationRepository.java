package com.diamate.backend.repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Repository;

/**
 * The recommendations table (baseline schema, UC-15): a clinician's notes and suggestions to a patient. Plain SQL,
 * like the other care repositories, because every read also needs the clinician's name from users.
 */
@Repository
public class RecommendationRepository {

    private static final String SELECT = """
            SELECT r.id, r.patient_id, r.clinician_id, u.first_name, u.last_name, r.message, r.created_at, r.read_at
            FROM recommendations r
            JOIN users u ON u.id = r.clinician_id
            """;

    private final NamedParameterJdbcTemplate jdbc;

    public RecommendationRepository(NamedParameterJdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** Newest first. */
    public List<RecommendationRow> findPage(long patientId, int limit, long offset) {
        return jdbc.query(SELECT + """
                WHERE r.patient_id = :patient
                ORDER BY r.created_at DESC, r.id DESC
                LIMIT :limit OFFSET :offset
                """,
                new MapSqlParameterSource()
                        .addValue("patient", patientId)
                        .addValue("limit", limit)
                        .addValue("offset", offset),
                ROW);
    }

    public long count(long patientId) {
        Long count = jdbc.queryForObject("SELECT count(*) FROM recommendations WHERE patient_id = :patient",
                Map.of("patient", patientId), Long.class);
        return count == null ? 0 : count;
    }

    public Optional<RecommendationRow> find(long patientId, long id) {
        return jdbc.query(SELECT + "WHERE r.id = :id AND r.patient_id = :patient",
                Map.of("id", id, "patient", patientId), ROW).stream().findFirst();
    }

    /** Returns the new id. The clinician must have a clinician_profiles row (every CLINICIAN gets one, V5). */
    public long insert(long patientId, long clinicianId, String message) {
        Long id = jdbc.queryForObject("""
                INSERT INTO recommendations (patient_id, clinician_id, message)
                VALUES (:patient, :clinician, :message)
                RETURNING id
                """,
                new MapSqlParameterSource()
                        .addValue("patient", patientId)
                        .addValue("clinician", clinicianId)
                        .addValue("message", message),
                Long.class);
        return id;
    }

    /** Sets read_at the first time only, so it keeps the moment the patient first read it. */
    public void markRead(long patientId, long id) {
        jdbc.update("UPDATE recommendations SET read_at = now() "
                + "WHERE id = :id AND patient_id = :patient AND read_at IS NULL",
                Map.of("id", id, "patient", patientId));
    }

    private static final RowMapper<RecommendationRow> ROW = (rs, i) -> new RecommendationRow(
            rs.getLong("id"),
            rs.getLong("patient_id"),
            rs.getLong("clinician_id"),
            rs.getString("first_name"),
            rs.getString("last_name"),
            rs.getString("message"),
            instant(rs, "created_at"),
            instant(rs, "read_at"));

    private static Instant instant(ResultSet rs, String column) throws SQLException {
        Timestamp value = rs.getTimestamp(column);
        return value == null ? null : value.toInstant();
    }

    public record RecommendationRow(long id, long patientId, long clinicianId, String clinicianFirstName,
            String clinicianLastName, String message, Instant createdAt, Instant readAt) {
    }
}
