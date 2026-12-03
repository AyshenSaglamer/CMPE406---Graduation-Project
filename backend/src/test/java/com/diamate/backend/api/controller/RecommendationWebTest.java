package com.diamate.backend.api.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.RecommendationResponse;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.JwtProperties;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.RecommendationService;

/**
 * Recommendation endpoints with the real SecurityConfig, real signed tokens, validation and GlobalExceptionHandler.
 * The service is a mock (its rules are tested in RecommendationServiceTest).
 */
@WebMvcTest(
        controllers = RecommendationController.class,
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
class RecommendationWebTest {

    private static final long PATIENT_ID = 5;
    private static final long CLINICIAN_ID = 2;
    private static final long CAREGIVER_ID = 3;
    private static final long NOTE_ID = 70;
    private static final String NOTES_URL = "/api/v1/patients/{patientId}/recommendations";
    private static final String READ_URL = NOTES_URL + "/{recommendationId}/read";

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtEncoder jwtEncoder;

    @Autowired
    private JwtProperties jwtProperties;

    @MockitoBean
    private RecommendationService service;

    @MockitoBean
    private UserRepository userRepository;

    @BeforeEach
    void everyAccountIsActive() {
        when(userRepository.findRoleForOpenSession(anyLong(), any(), any()))
                .thenAnswer(call -> Optional.of(roleOf(call.getArgument(0))));
    }

    @Test
    void withoutTokenIs401() throws Exception {
        mockMvc.perform(get(NOTES_URL, PATIENT_ID)).andExpect(status().isUnauthorized());
        mockMvc.perform(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON)
                .content("{\"message\":\"Hi\"}")).andExpect(status().isUnauthorized());
        verifyNoInteractions(service);
    }

    @Test
    void aClinicianWritesANoteAndGets201() throws Exception {
        when(service.create(CLINICIAN_ID, PATIENT_ID, "Walk after dinner.")).thenReturn(note(null));

        as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON)
                .content("{\"message\":\"Walk after dinner.\"}"), CLINICIAN_ID)
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").value(NOTE_ID))
                .andExpect(jsonPath("$.clinicianLastName").value("Kaya"))
                .andExpect(jsonPath("$.readAt").doesNotExist());
    }

    @Test
    void onlyAClinicianWritesNotes() throws Exception {
        for (long id : new long[] { PATIENT_ID, CAREGIVER_ID }) {
            as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"message\":\"Hi\"}"), id)
                    .andExpect(status().isForbidden());
        }
        verifyNoInteractions(service);
    }

    @Test
    void anEmptyOrTooLongNoteIs400() throws Exception {
        as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content("{\"message\":\"  \"}"),
                CLINICIAN_ID).andExpect(status().isBadRequest());
        as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON)
                .content("{\"message\":\"" + "a".repeat(2001) + "\"}"), CLINICIAN_ID)
                .andExpect(status().isBadRequest());
        verifyNoInteractions(service);
    }

    @Test
    void listReturnsAPageForTheCaller() throws Exception {
        when(service.list(PATIENT_ID, PATIENT_ID, 0, 50))
                .thenReturn(new PageResponse<>(List.of(note(null)), 0, 50, 1, 1));

        as(get(NOTES_URL, PATIENT_ID), PATIENT_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.totalElements").value(1))
                .andExpect(jsonPath("$.items[0].message").value("Walk after dinner."));
        verify(service).list(PATIENT_ID, PATIENT_ID, 0, 50);
    }

    @Test
    void onlyThePatientRoleMarksAsRead() throws Exception {
        when(service.markRead(PATIENT_ID, PATIENT_ID, NOTE_ID))
                .thenReturn(note(Instant.parse("2026-12-04T08:00:00Z")));

        as(post(READ_URL, PATIENT_ID, NOTE_ID), PATIENT_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.readAt").value("2026-12-04T08:00:00Z"));
        as(post(READ_URL, PATIENT_ID, NOTE_ID), CLINICIAN_ID).andExpect(status().isForbidden());
    }

    // ---------- helpers ----------

    private static RecommendationResponse note(Instant readAt) {
        return new RecommendationResponse(NOTE_ID, PATIENT_ID, CLINICIAN_ID, "Elif", "Kaya", "Walk after dinner.",
                Instant.parse("2026-12-03T09:00:00Z"), readAt);
    }

    /** Sends the request with a real token signed by the application's JwtEncoder. */
    private ResultActions as(MockHttpServletRequestBuilder request, long userId) throws Exception {
        return mockMvc.perform(request.header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(userId, roleOf(userId))));
    }

    private String tokenFor(long userId, Role role) {
        User user = new User("First", "Last", LocalDate.of(2000, 1, 15), Gender.OTHER, role, "u" + userId + "@example.com", "hash");
        ReflectionTestUtils.setField(user, "id", userId);
        return new JwtService(jwtEncoder, jwtProperties, Clock.systemUTC()).generateToken(user, java.util.UUID.randomUUID());
    }

    private static Role roleOf(long id) {
        if (id == CLINICIAN_ID) {
            return Role.CLINICIAN;
        }
        return id == CAREGIVER_ID ? Role.CAREGIVER : Role.PATIENT;
    }
}
