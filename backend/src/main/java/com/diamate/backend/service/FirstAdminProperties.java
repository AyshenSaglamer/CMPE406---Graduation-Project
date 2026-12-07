package com.diamate.backend.service;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * diamate.admin.* in application.yml: the first ADMIN of an empty installation (FirstAdminSeeder). email and password
 * come from DIAMATE_ADMIN_EMAIL and DIAMATE_ADMIN_PASSWORD (never from the code or the repository); both empty means
 * no seed.
 */
@ConfigurationProperties(prefix = "diamate.admin")
public record FirstAdminProperties(String email, String password, @DefaultValue("DiaMate") String firstName,
        @DefaultValue("Admin") String lastName) {
}
