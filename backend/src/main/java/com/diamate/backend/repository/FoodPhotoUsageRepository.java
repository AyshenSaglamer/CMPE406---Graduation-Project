package com.diamate.backend.repository;

import java.time.LocalDate;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Repository;

/** Meal photos per user and day (food_photo_usage, V18). Plain SQL: checking and counting must be one statement. */
@Repository
public class FoodPhotoUsageRepository {

    private final NamedParameterJdbcTemplate jdbc;

    public FoodPhotoUsageRepository(NamedParameterJdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /**
     * Counts one photo of this day; false (and nothing counted) when the user already has {@code limit} of them.
     * One statement, so parallel photos wait for each other on the row and cannot all pass the limit.
     */
    public boolean tryUse(long userId, LocalDate day, int limit) {
        return jdbc.update("""
                INSERT INTO food_photo_usage AS u (user_id, usage_date, photo_count)
                VALUES (:user, :day, 1)
                ON CONFLICT (user_id) DO UPDATE
                SET photo_count = CASE WHEN u.usage_date = :day THEN u.photo_count + 1 ELSE 1 END,
                    usage_date = :day
                WHERE u.usage_date <> :day OR u.photo_count < :limit
                """, new MapSqlParameterSource("user", userId).addValue("day", day).addValue("limit", limit)) == 1;
    }

    /** Takes back one photo counted on this day. Does nothing when a new day has started since. */
    public void giveBack(long userId, LocalDate day) {
        jdbc.update("""
                UPDATE food_photo_usage SET photo_count = photo_count - 1
                WHERE user_id = :user AND usage_date = :day AND photo_count > 0
                """, new MapSqlParameterSource("user", userId).addValue("day", day));
    }
}
