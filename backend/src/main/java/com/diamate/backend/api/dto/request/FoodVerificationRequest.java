package com.diamate.backend.api.dto.request;

import jakarta.validation.constraints.NotNull;

/** Body of PATCH /api/v1/admin/foods/{foodId}/verification. */
public record FoodVerificationRequest(@NotNull(message = "Verified is required") Boolean verified) {
}
