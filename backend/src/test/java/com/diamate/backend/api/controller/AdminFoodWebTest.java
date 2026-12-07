package com.diamate.backend.api.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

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

import com.diamate.backend.api.dto.request.FoodCreateRequest;
import com.diamate.backend.api.dto.request.FoodUpdateRequest;
import com.diamate.backend.api.dto.response.AdminFoodResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.JwtProperties;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.FoodCatalogService;

/** /admin/foods with the real SecurityConfig, signed tokens and validation; the service is a mock. */
@WebMvcTest(
        controllers = AdminFoodController.class,
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
class AdminFoodWebTest {

    private static final long ADMIN_ID = 1;
    private static final long CLINICIAN_ID = 2;
    private static final long PATIENT_ID = 5;
    private static final String FOODS = "/api/v1/admin/foods";
    private static final String VALID_FOOD = """
            {"name":"menemen","displayName":"Menemen","kcalPer100g":110.0,"carbsGPer100g":4.5,
             "proteinGPer100g":6.0,"fatGPer100g":8.0,"defaultServingG":250,"nutritionSource":"TürKomp"}""";

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtEncoder jwtEncoder;

    @Autowired
    private JwtProperties jwtProperties;

    @MockitoBean
    private FoodCatalogService service;

    @MockitoBean
    private UserRepository userRepository;

    @BeforeEach
    void everyAccountIsActive() {
        when(userRepository.findRoleForOpenSession(anyLong(), any(), any()))
                .thenAnswer(call -> Optional.of(roleOf(call.getArgument(0))));
    }

    @Test
    void onlyAnAdminReachesTheCatalog() throws Exception {
        for (long id : new long[] { CLINICIAN_ID, PATIENT_ID }) {
            as(get(FOODS), id).andExpect(status().isForbidden());
            as(post(FOODS).contentType(MediaType.APPLICATION_JSON).content(VALID_FOOD), id)
                    .andExpect(status().isForbidden());
            as(patch(FOODS + "/76/verification").contentType(MediaType.APPLICATION_JSON)
                    .content("{\"verified\":true}"), id).andExpect(status().isForbidden());
        }
        mockMvc.perform(get(FOODS)).andExpect(status().isUnauthorized());
        verifyNoInteractions(service);
    }

    @Test
    void listPassesTheFiltersThrough() throws Exception {
        when(service.search("pide", false, 0, 50)).thenReturn(new PageResponse<>(List.of(food(false)), 0, 50, 1, 1));

        as(get(FOODS).param("q", "pide").param("verified", "false"), ADMIN_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].name").value("menemen"))
                .andExpect(jsonPath("$.items[0].verified").value(false));
        verify(service).search("pide", false, 0, 50);
    }

    @Test
    void createReturns201WithLocation() throws Exception {
        when(service.create(any(Long.class), any(FoodCreateRequest.class))).thenReturn(food(false));

        as(post(FOODS).contentType(MediaType.APPLICATION_JSON).content(VALID_FOOD), ADMIN_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/admin/foods/300"))
                .andExpect(jsonPath("$.id").value(300));
        verify(service).create(ADMIN_ID, new FoodCreateRequest("menemen", "Menemen", new BigDecimal("110.0"),
                new BigDecimal("4.5"), new BigDecimal("6.0"), new BigDecimal("8.0"), new BigDecimal("250"), "TürKomp"));
    }

    @Test
    void badFoodFieldsAre400() throws Exception {
        as(post(FOODS).contentType(MediaType.APPLICATION_JSON).content("""
                {"name":"Menemen Plate","displayName":"","kcalPer100g":-1,"carbsGPer100g":101,
                 "proteinGPer100g":-2,"fatGPer100g":100.25,"defaultServingG":0}"""), ADMIN_ID)
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.name").exists())
                .andExpect(jsonPath("$.errors.displayName").exists())
                .andExpect(jsonPath("$.errors.kcalPer100g").exists())
                .andExpect(jsonPath("$.errors.carbsGPer100g").exists())
                .andExpect(jsonPath("$.errors.proteinGPer100g").exists())
                .andExpect(jsonPath("$.errors.fatGPer100g").exists())
                .andExpect(jsonPath("$.errors.defaultServingG").exists());
        verifyNoInteractions(service);
    }

    @Test
    void updateSendsTheEditableFields() throws Exception {
        FoodUpdateRequest request = new FoodUpdateRequest("Menemen (with cheese)", new BigDecimal("140.0"),
                new BigDecimal("4.0"), new BigDecimal("7.5"), null, new BigDecimal("250"), "TürKomp");
        when(service.update(ADMIN_ID, 300L, request)).thenReturn(food(false));

        as(put(FOODS + "/300").contentType(MediaType.APPLICATION_JSON).content("""
                {"displayName":"Menemen (with cheese)","kcalPer100g":140.0,"carbsGPer100g":4.0,
                 "proteinGPer100g":7.5,"defaultServingG":250,"nutritionSource":"TürKomp"}"""), ADMIN_ID)
                .andExpect(status().isOk());
        verify(service).update(ADMIN_ID, 300L, request);
    }

    @Test
    void verificationNeedsTrueOrFalse() throws Exception {
        when(service.setVerified(ADMIN_ID, 300L, true)).thenReturn(food(true));

        as(patch(FOODS + "/300/verification").contentType(MediaType.APPLICATION_JSON).content("{\"verified\":true}"),
                ADMIN_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.verified").value(true));
        as(patch(FOODS + "/300/verification").contentType(MediaType.APPLICATION_JSON).content("{}"), ADMIN_ID)
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.verified").value("Verified is required"));
    }

    // ---------- helpers ----------

    private static AdminFoodResponse food(boolean verified) {
        return new AdminFoodResponse(300L, "menemen", "Menemen", new BigDecimal("110.0"), new BigDecimal("4.5"),
                new BigDecimal("6.0"), new BigDecimal("8.0"), new BigDecimal("250.0"), "TürKomp", verified, null, Instant.parse("2026-12-06T10:00:00Z"));
    }

    private ResultActions as(MockHttpServletRequestBuilder request, long userId) throws Exception {
        return mockMvc.perform(request.header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(userId)));
    }

    private String tokenFor(long userId) {
        User user = new User("First", "Last", LocalDate.of(2000, 1, 15), Gender.OTHER, roleOf(userId),
                "u" + userId + "@example.com", "hash");
        ReflectionTestUtils.setField(user, "id", userId);
        return new JwtService(jwtEncoder, jwtProperties, Clock.systemUTC()).generateToken(user, UUID.randomUUID());
    }

    private static Role roleOf(long id) {
        if (id == ADMIN_ID) {
            return Role.ADMIN;
        }
        return id == CLINICIAN_ID ? Role.CLINICIAN : Role.PATIENT;
    }
}
