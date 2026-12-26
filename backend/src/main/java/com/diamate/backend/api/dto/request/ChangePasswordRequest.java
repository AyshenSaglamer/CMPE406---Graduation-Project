package com.diamate.backend.api.dto.request;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** POST /api/v1/auth/password. More rules for the new password are in PasswordPolicy, as at registration. */
public record ChangePasswordRequest(

        @NotBlank(message = "Current password is required")
        @Size(max = 200, message = "Password is too long")
        String currentPassword,

        @NotBlank(message = "New password is required")
        @Size(min = 8, message = "Password must be at least 8 characters")
        String newPassword) {
}
