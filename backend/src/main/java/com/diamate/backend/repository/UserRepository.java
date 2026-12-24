package com.diamate.backend.repository;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import jakarta.persistence.LockModeType;

import com.diamate.backend.api.dto.response.SystemStatusResponse.RoleCount;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;

public interface UserRepository extends JpaRepository<User, Long> {

    // lower(...) on both sides matches the unique index ux_users_email_lower,
    // so lookups are case-insensitive and use the index.
    @Query("select u from User u where lower(u.email) = lower(:email)")
    Optional<User> findByEmail(@Param("email") String email);

    // Login only: the same lookup with SELECT ... FOR UPDATE. Parallel logins to one account wait for each other
    // until the transaction ends, so each one sees the counter and the lock the previous one committed. Without it,
    // a burst of parallel guesses all read "not locked" and get past the limit of 5.
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select u from User u where lower(u.email) = lower(:email)")
    Optional<User> findByEmailForLogin(@Param("email") String email);

    // Password change: the row lock of findByEmailForLogin, for the same reason (parallel guesses).
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select u from User u where u.id = :id")
    Optional<User> findByIdForUpdate(@Param("id") long id);

    @Query("select count(u) > 0 from User u where lower(u.email) = lower(:email)")
    boolean existsByEmail(@Param("email") String email);

    boolean existsByRole(Role role);

    /** Accounts per role, all and active (GET /admin/system). A role without accounts has no row. */
    default List<RoleCount> countByRole() {
        return countRowsByRole().stream().map(row -> new RoleCount((Role) row[0], ((Number) row[1]).longValue(),
                ((Number) row[2]).longValue())).toList();
    }

    @Query("select u.role, count(u), sum(case when u.active = true then 1 else 0 end) from User u group by u.role")
    List<Object[]> countRowsByRole();

    /**
     * The admin's account list (GET /admin/users). Every filter is optional (null = no filter). pattern is a LIKE
     * pattern with % and _ already escaped by \ (UserService); it is compared lower case with the email and with
     * "first last". A dependent has no email, so only their name can match. Oldest account first.
     * cast(... as String): a null parameter still has a type for PostgreSQL inside lower(...).
     */
    @Query(value = """
            select u from User u
            where (:role is null or u.role = :role)
              and (:active is null or u.active = :active)
              and (cast(:pattern as String) is null
                   or lower(u.email) like lower(cast(:pattern as String)) escape '\\'
                   or lower(concat(u.firstName, ' ', u.lastName)) like lower(cast(:pattern as String)) escape '\\')
            order by u.id asc""")
    Page<User> search(@Param("role") Role role, @Param("active") Boolean active, @Param("pattern") String pattern,
            Pageable pageable);

    // Checked on every request with a token (ActiveAccountValidator): the role of the user if the account exists and
    // is active, can log in (not a dependent without an account, V12) and the token's login session is still open
    // (not logged out, not expired), otherwise empty. One small
    // query instead of loading the whole user.
    @Query("""
            select u.role from User u, AuthSession s
            where u.id = :id and u.active = true and u.passwordHash is not null and u.email is not null
              and s.id = :sessionId and s.userId = u.id and s.revokedAt is null and s.expiresAt > :now""")
    Optional<Role> findRoleForOpenSession(@Param("id") long id, @Param("sessionId") UUID sessionId,
            @Param("now") Instant now);

    // Failed logins are counted in the database with "+ 1" instead of read-change-write in Java: parallel attempts
    // wait for each other's row lock, so none of them can overwrite another's count and slip past the limit.
    @Modifying
    @Query("update User u set u.failedLoginAttempts = u.failedLoginAttempts + 1 where u.id = :id")
    void incrementFailedLoginAttempts(@Param("id") long id);

    @Query("select u.failedLoginAttempts from User u where u.id = :id")
    int findFailedLoginAttempts(@Param("id") long id);

    // The counter starts again from 0, so after the lock ends the user has the full number of attempts again.
    @Modifying
    @Query("update User u set u.failedLoginAttempts = 0, u.lockedUntil = :until where u.id = :id")
    void lockAccount(@Param("id") long id, @Param("until") Instant until);
    
}