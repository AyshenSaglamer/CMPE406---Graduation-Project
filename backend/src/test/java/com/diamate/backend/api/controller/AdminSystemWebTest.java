package com.diamate.backend.api.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.diamate.backend.api.dto.response.SystemStatusResponse;
import com.diamate.backend.api.dto.response.SystemStatusResponse.FoodCounts;
import com.diamate.backend.api.dto.response.SystemStatusResponse.RoleCount;
import com.diamate.backend.api.dto.response.SystemStatusResponse.ServiceStatus;
import com.diamate.backend.api.dto.response.SystemStatusResponse.UserCounts;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.JwtProperties;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.SystemStatusService;

/** GET /admin/system with the real SecurityConfig and signed tokens; the service is a mock. */
@WebMvcTest(
        controllers = AdminSystemController.class,
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
class AdminSystemWebTest {

    private static final long ADMIN_ID = 1;
    private static final long CLINICIAN_ID = 2;

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtEncoder jwtEncoder;

    @Autowired
    private JwtProperties jwtProperties;

    @MockitoBean
    private SystemStatusService service;

    @MockitoBean
    private UserRepository userRepository;

    @BeforeEach
    void everyAccountIsActive() {
        when(userRepository.findRoleForOpenSession(anyLong(), any(), any()))
                .thenAnswer(call -> Optional.of((long) call.getArgument(0) == ADMIN_ID ? Role.ADMIN : Role.CLINICIAN));
    }

    @Test
    void anAdminSeesCountsAndServices() throws Exception {
        when(service.status()).thenReturn(new SystemStatusResponse(Instant.parse("2026-12-06T12:00:00Z"),
                new UserCounts(43, 41, List.of(new RoleCount(Role.PATIENT, 40, 38))), new FoodCounts(125, 7),
                List.of(new ServiceStatus("backend", "UP", null), new ServiceStatus("food-vision", "DOWN", null))));

        as(get("/api/v1/admin/system"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.users.total").value(43))
                .andExpect(jsonPath("$.users.byRole[0].role").value("PATIENT"))
                .andExpect(jsonPath("$.foods.verified").value(7))
                .andExpect(jsonPath("$.services[1].name").value("food-vision"))
                .andExpect(jsonPath("$.services[1].status").value("DOWN"));
    }

    @Test
    void othersGet403AndNoTokenGets401() throws Exception {
        as(get("/api/v1/admin/system"), CLINICIAN_ID, Role.CLINICIAN).andExpect(status().isForbidden());
        mockMvc.perform(get("/api/v1/admin/system")).andExpect(status().isUnauthorized());
        verifyNoInteractions(service);
    }

    private ResultActions as(MockHttpServletRequestBuilder request, long userId, Role role) throws Exception {
        User user = new User("First", "Last", LocalDate.of(2000, 1, 15), Gender.OTHER, role,
                "u" + userId + "@example.com", "hash");
        ReflectionTestUtils.setField(user, "id", userId);
        String token = new JwtService(jwtEncoder, jwtProperties, Clock.systemUTC()).generateToken(user, UUID.randomUUID());
        return mockMvc.perform(request.header(HttpHeaders.AUTHORIZATION, "Bearer " + token));
    }
}
