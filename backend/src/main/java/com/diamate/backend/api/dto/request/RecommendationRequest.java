package com.diamate.backend.api.dto.request;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** Body of POST /patients/{patientId}/recommendations. The text is advisory: DiaMate is not a diagnostic tool. */
public record RecommendationRequest(
        @NotBlank(message = "Message is required")
        @Size(max = RecommendationRequest.MAX_LENGTH,
                message = "Message must be at most " + RecommendationRequest.MAX_LENGTH + " characters")
        String message) {

    public static final int MAX_LENGTH = 2000;
}
