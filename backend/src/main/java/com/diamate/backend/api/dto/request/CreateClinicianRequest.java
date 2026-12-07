package com.diamate.backend.api.dto.request;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * POST /admin/clinicians: an ADMIN opens a doctor's account (doctors do not sign up themselves). The password is a
 * temporary one the admin hands to the doctor; it follows the same rules as any password (PasswordPolicy). Birth
 * date and gender are not asked here, so they stay empty for these accounts.
 */
public record CreateClinicianRequest(

        @NotBlank(message = "First name is required")
        @Size(max = 50, message = "First name must be at most 50 characters")
        @Pattern(regexp = RegisterRequest.NAME_PATTERN,
                message = "First name may only contain letters, spaces, apostrophes, hyphens and dots")
        String firstName,

        @NotBlank(message = "Last name is required")
        @Size(max = 50, message = "Last name must be at most 50 characters")
        @Pattern(regexp = RegisterRequest.NAME_PATTERN,
                message = "Last name may only contain letters, spaces, apostrophes, hyphens and dots")
        String lastName,

        @NotBlank(message = "Email is required")
        @Email(message = "Email format is invalid")
        @Size(max = 150, message = "Email must be at most 150 characters")
        String email,

        @NotBlank(message = "Password is required")
        @Size(min = 8, message = "Password must be at least 8 characters")
        String password) {
}
