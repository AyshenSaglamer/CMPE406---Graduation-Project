package com.diamate.backend.service;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.stereotype.Component;

import com.diamate.backend.entity.Role;
import com.diamate.backend.repository.UserRepository;

/**
 * At startup: if the database has no ADMIN and DIAMATE_ADMIN_EMAIL / DIAMATE_ADMIN_PASSWORD are set, opens that ADMIN
 * (doctors' accounts can only be opened by an admin, and no API makes admins). Once any ADMIN exists this does
 * nothing, so a restart or a changed variable never resets a password: change it in the app instead. A half-set pair,
 * a password the policy refuses or an email another account already has stops the start (a configuration mistake
 * should not go unnoticed).
 */
@Component
@EnableConfigurationProperties(FirstAdminProperties.class)
public class FirstAdminSeeder implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(FirstAdminSeeder.class);

    private final FirstAdminProperties properties;
    private final UserRepository users;
    private final AuthService authService;

    public FirstAdminSeeder(FirstAdminProperties properties, UserRepository users, AuthService authService) {
        this.properties = properties;
        this.users = users;
        this.authService = authService;
    }

    @Override
    public void run(ApplicationArguments args) {
        String email = trimmed(properties.email());
        String password = properties.password() == null || properties.password().isBlank() ? null : properties.password();
        if (email == null && password != null) {
            throw new IllegalStateException("DIAMATE_ADMIN_PASSWORD is set but DIAMATE_ADMIN_EMAIL is not");
        }
        if (email != null && password == null) {
            throw new IllegalStateException("DIAMATE_ADMIN_EMAIL is set but DIAMATE_ADMIN_PASSWORD is not");
        }
        if (users.existsByRole(Role.ADMIN)) {
            return;
        }
        if (email == null) {
            log.warn("There is no ADMIN account: set DIAMATE_ADMIN_EMAIL and DIAMATE_ADMIN_PASSWORD to create the first"
                    + " one at the next start (only an admin can open doctors' accounts)");
            return;
        }
        try {
            long id = authService.createFirstAdmin(properties.firstName(), properties.lastName(), email, password);
            log.info("Created the first ADMIN account (user id {}) from DIAMATE_ADMIN_EMAIL", id);
        } catch (RuntimeException e) {
            throw new IllegalStateException("The first ADMIN account could not be created from DIAMATE_ADMIN_EMAIL /"
                    + " DIAMATE_ADMIN_PASSWORD: " + e.getMessage(), e);
        }
    }

    private static String trimmed(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }
}
