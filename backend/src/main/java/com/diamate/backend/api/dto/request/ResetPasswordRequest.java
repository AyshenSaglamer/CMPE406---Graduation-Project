package com.diamate.backend.api.dto.request;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/** POST /api/v1/auth/password/reset. More rules for the new password are in PasswordPolicy, as at registration. */
public record ResetPasswordRequest(

        @NotBlank(message = "Email is required")
        @Size(max = 150, message = "Email is too long")
        String email,

        @NotNull(message = "Code is required")
        @Pattern(regexp = "[0-9]{6}", message = "The code has 6 digits")
        String code,

        @NotBlank(message = "New password is required")
        @Size(min = 8, message = "Password must be at least 8 characters")
        String newPassword) {
}
