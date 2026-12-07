package com.diamate.backend.api.controller;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.startsWith;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Base64;
import java.util.List;
import java.util.Optional;

import javax.crypto.spec.SecretKeySpec;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.context.event.ApplicationEvents;
import org.springframework.test.context.event.RecordApplicationEvents;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.diamate.backend.api.dto.request.CreateClinicianRequest;
import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.CareTeamPatientResponse;
import com.diamate.backend.api.dto.response.CareTeamPatientSummaryResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.PatientOverviewResponse;
import com.diamate.backend.api.dto.response.ProfileResponse;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.JwtProperties;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.RoleAccessDeniedEvent;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.AlertService;
import com.diamate.backend.service.AuthService;
import com.diamate.backend.service.DependentService;
import com.diamate.backend.service.PatientService;
import com.diamate.backend.service.UserService;

/**
 * Role-based access: real SecurityConfig and real signed tokens (so the "role" claim -> ROLE_x mapping is
 * tested too); the services are mocks, so no database is needed. Data-level rules (which patient a clinician
 * may see) are tested in PatientServiceTest and against the real database with Postman.
 */
@WebMvcTest(
        controllers = { UserController.class, AdminController.class, CareTeamController.class, PatientController.class },
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
@RecordApplicationEvents
class RbacWebTest {

    private static final long PATIENT_ID = 5;
    private static final long CLINICIAN_ID = 2;
    private static final long CAREGIVER_ID = 4;
    private static final long ADMIN_ID = 1;

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtEncoder jwtEncoder;

    @Autowired
    private JwtProperties jwtProperties;

    @Autowired
    private ApplicationEvents events;

    @MockitoBean
    private UserService userService;

    @MockitoBean
    private AuthService authService;

    @MockitoBean
    private PatientService patientService;

    @MockitoBean
    private AlertService alertService;

    @MockitoBean
    private DependentService dependentService;

    @MockitoBean
    private UserRepository userRepository;

    // Every test account exists, is active and still has the role written in its token.
    @BeforeEach
    void everyAccountIsActive() {
        when(userRepository.findRoleForOpenSession(anyLong(), any(), any())).thenAnswer(call -> Optional.of(roleOf(call.getArgument(0))));
    }

    // ---------- 401: no or bad token ----------

    @Test
    void requestWithoutTokenGets401ProblemDetail() throws Exception {
        mockMvc.perform(get("/api/v1/users/me"))
                .andExpect(status().isUnauthorized())
                .andExpect(header().string(HttpHeaders.WWW_AUTHENTICATE, startsWith("Bearer")))
                .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON))
                .andExpect(jsonPath("$.status").value(401))
                .andExpect(jsonPath("$.detail").value("Authentication required"))
                .andExpect(jsonPath("$.instance").value("/api/v1/users/me"));
    }

    @Test
    void malformedTokenGets401() throws Exception {
        mockMvc.perform(get("/api/v1/users/me").header(HttpHeaders.AUTHORIZATION, "Bearer abc.def.ghi"))
                .andExpect(status().isUnauthorized())
                .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON))
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
    }

    @Test
    void expiredTokenGets401() throws Exception {
        Instant twoHoursAgo = Instant.now().minusSeconds(7200);
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer(jwtProperties.issuer())
                .subject(String.valueOf(PATIENT_ID))
                .issuedAt(twoHoursAgo)
                .expiresAt(twoHoursAgo.plusSeconds(3600))
                .claim(JwtService.ROLE_CLAIM, "PATIENT")
                .build();
        String expired = jwtEncoder.encode(JwtEncoderParameters.from(JwsHeader.with(MacAlgorithm.HS256).build(), claims))
                .getTokenValue();

        mockMvc.perform(get("/api/v1/users/me").header(HttpHeaders.AUTHORIZATION, "Bearer " + expired))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(userService);
        verify(userRepository, never()).findRoleForOpenSession(anyLong(), any(), any()); // the database is only asked for otherwise valid tokens
    }

    @Test
    void tokenOfADisabledAccountIs401() throws Exception {
        // The token itself is valid (signature, expiry), but the account was disabled after it was issued.
        when(userRepository.findRoleForOpenSession(eq(PATIENT_ID), any(), any())).thenReturn(Optional.empty());

        as(get("/api/v1/users/me"), PATIENT_ID, Role.PATIENT)
                .andExpect(status().isUnauthorized())
                .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON))
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(userService);
    }

    @Test
    void tokenWithAnOutdatedRoleIs401() throws Exception {
        // The token says CLINICIAN, but the role was changed to CAREGIVER after the token was issued.
        when(userRepository.findRoleForOpenSession(eq(CLINICIAN_ID), any(), any())).thenReturn(Optional.of(Role.CAREGIVER));

        as(get("/api/v1/care-team/patients"), CLINICIAN_ID, Role.CLINICIAN)
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(patientService);
    }

    @Test
    void tokenSignedWithAnotherKeyIs401() throws Exception {
        // Same claims as a real token, but signed by someone who does not know our JWT_SECRET.
        SecretKeySpec otherKey = new SecretKeySpec(
                "another-key-of-at-least-32-bytes-0123456789".getBytes(StandardCharsets.UTF_8), "HmacSHA256");
        JwtEncoder forger = NimbusJwtEncoder.withSecretKey(otherKey).algorithm(MacAlgorithm.HS256).build();

        bearer(get("/api/v1/users/me"), signed(forger, jwtProperties.issuer(), "PATIENT"))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(userService);
        verify(userRepository, never()).findRoleForOpenSession(anyLong(), any(), any());
    }

    @Test
    void tokenOfAnotherIssuerIs401() throws Exception {
        bearer(get("/api/v1/users/me"), signed(jwtEncoder, "someone-else", "PATIENT"))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(userService);
        verify(userRepository, never()).findRoleForOpenSession(anyLong(), any(), any());
    }

    @Test
    void unsignedTokenIs401() throws Exception {
        // "alg": "none" and no signature: a classic attack on libraries that trust the header's algorithm.
        long now = Instant.now().getEpochSecond();
        String header = base64Url("{\"alg\":\"none\",\"typ\":\"JWT\"}");
        String payload = base64Url("{\"iss\":\"" + jwtProperties.issuer() + "\",\"sub\":\"" + PATIENT_ID
                + "\",\"role\":\"ADMIN\",\"iat\":" + now + ",\"exp\":" + (now + 3600) + "}");

        bearer(get("/api/v1/admin/users"), header + "." + payload + ".")
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(userService);
    }

    @Test
    void tokenWithoutARoleIs401() throws Exception {
        bearer(get("/api/v1/users/me"), signed(jwtEncoder, jwtProperties.issuer(), null))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Invalid or expired access token"));
        verifyNoInteractions(userService);
    }

    @Test
    void tokenIsOnlyReadFromTheBearerHeader() throws Exception {
        String valid = tokenFor(PATIENT_ID, Role.PATIENT);

        // In the URL it would end up in server and proxy logs, so it is not accepted there.
        mockMvc.perform(get("/api/v1/users/me").param("access_token", valid))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Authentication required"));
        // Only Bearer: there is no username/password (Basic) login on API endpoints.
        mockMvc.perform(get("/api/v1/users/me").header(HttpHeaders.AUTHORIZATION, "Basic dXNlcjpwYXNzd29yZA=="))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.detail").value("Authentication required"));
        verifyNoInteractions(userService);
    }

    // ---------- /users/me: any role, own profile ----------

    @Test
    void everyRoleCanReadItsOwnProfile() throws Exception {
        when(userService.getProfile(anyLong())).thenAnswer(invocation -> new ProfileResponse(
                invocation.getArgument(0), "First", "Last", "x@example.com", Role.PATIENT,
                LocalDate.of(2000, 1, 15), Gender.FEMALE));

        for (long id : new long[] { PATIENT_ID, CLINICIAN_ID, CAREGIVER_ID, ADMIN_ID }) {
            as(get("/api/v1/users/me"), id, roleOf(id))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.id").value(id))
                    .andExpect(jsonPath("$.dateOfBirth").value("2000-01-15"));
            verify(userService).getProfile(id); // the id comes from the token, never from the request
        }
    }

    // ---------- /admin/users: ADMIN only ----------

    @Test
    void a403IsReportedForTheAuditLogWithWhoMethodAndPath() throws Exception {
        as(get("/api/v1/admin/users?page=1"), PATIENT_ID, Role.PATIENT).andExpect(status().isForbidden());

        // The path is stored without the query string.
        assertThat(events.stream(RoleAccessDeniedEvent.class))
                .containsExactly(new RoleAccessDeniedEvent(PATIENT_ID, "GET", "/api/v1/admin/users"));
    }

    @Test
    void a401IsNotReportedAsARoleRefusal() throws Exception {
        mockMvc.perform(get("/api/v1/admin/users")).andExpect(status().isUnauthorized());

        assertThat(events.stream(RoleAccessDeniedEvent.class)).isEmpty();
    }

    @Test
    void nonAdminRolesGet403OnAdminEndpoints() throws Exception {
        for (long id : new long[] { PATIENT_ID, CLINICIAN_ID, CAREGIVER_ID }) {
            as(get("/api/v1/admin/users"), id, roleOf(id))
                    .andExpect(status().isForbidden())
                    .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON))
                    .andExpect(jsonPath("$.status").value(403))
                    .andExpect(jsonPath("$.detail").value("You do not have permission to access this resource"));
        }
        verifyNoInteractions(userService);
    }

    @Test
    void adminChangesTheStatusOfAnAccount() throws Exception {
        when(userService.changeStatus(ADMIN_ID, PATIENT_ID, false)).thenReturn(new AdminUserResponse(
                PATIENT_ID, "Demo Patient", "01", "patient01@diamate.example", Role.PATIENT, false, true, Instant.now(), null));

        as(patch("/api/v1/admin/users/{id}/status", PATIENT_ID).contentType(MediaType.APPLICATION_JSON)
                .content("{\"active\":false}"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.active").value(false));
        verify(userService).changeStatus(ADMIN_ID, PATIENT_ID, false); // the admin's id comes from the token
    }

    @Test
    void accountStatusNeedsAdminAndAValidBody() throws Exception {
        for (long id : new long[] { PATIENT_ID, CLINICIAN_ID, CAREGIVER_ID }) {
            as(patch("/api/v1/admin/users/{id}/status", 9L).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"active\":true}"), id, roleOf(id))
                    .andExpect(status().isForbidden());
        }
        as(patch("/api/v1/admin/users/{id}/status", 9L).contentType(MediaType.APPLICATION_JSON).content("{}"),
                ADMIN_ID, Role.ADMIN)
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.active").value("Active is required"));
        as(patch("/api/v1/admin/users/{id}/status", 9L).contentType(MediaType.APPLICATION_JSON)
                .content("{\"active\":\"maybe\"}"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.active").value("Must be true or false"));
        verifyNoInteractions(userService);
    }

    @Test
    void adminCreatesAClinicianAccount() throws Exception {
        CreateClinicianRequest request = new CreateClinicianRequest("Ayşe", "Demir", "ayse.demir@example.com",
                "TempPass42");
        when(authService.createClinician(ADMIN_ID, request)).thenReturn(new AdminUserResponse(
                43L, "Ayşe", "Demir", "ayse.demir@example.com", Role.CLINICIAN, true, false, Instant.now(), null));

        as(post("/api/v1/admin/clinicians").contentType(MediaType.APPLICATION_JSON).content(
                "{\"firstName\":\"Ayşe\",\"lastName\":\"Demir\",\"email\":\"ayse.demir@example.com\","
                        + "\"password\":\"TempPass42\"}"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/admin/users/43"))
                .andExpect(jsonPath("$.id").value(43))
                .andExpect(jsonPath("$.role").value("CLINICIAN"))
                .andExpect(jsonPath("$.password").doesNotExist());
        verify(authService).createClinician(ADMIN_ID, request); // the admin's id comes from the token
    }

    @Test
    void creatingAClinicianNeedsAdminAndAValidBody() throws Exception {
        String body = "{\"firstName\":\"Ayşe\",\"lastName\":\"Demir\",\"email\":\"a@example.com\","
                + "\"password\":\"TempPass42\"}";
        for (long id : new long[] { PATIENT_ID, CLINICIAN_ID, CAREGIVER_ID }) {
            as(post("/api/v1/admin/clinicians").contentType(MediaType.APPLICATION_JSON).content(body), id, roleOf(id))
                    .andExpect(status().isForbidden());
        }
        as(post("/api/v1/admin/clinicians").contentType(MediaType.APPLICATION_JSON).content(
                "{\"firstName\":\"\",\"lastName\":\"Demir\",\"email\":\"not-an-email\",\"password\":\"short\"}"),
                ADMIN_ID, Role.ADMIN)
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.firstName").value("First name is required"))
                .andExpect(jsonPath("$.errors.email").value("Email format is invalid"))
                .andExpect(jsonPath("$.errors.password").value("Password must be at least 8 characters"));
        verifyNoInteractions(authService);
    }

    @Test
    void careTeamAlertsAreForCliniciansAndCaregiversOnly() throws Exception {
        when(alertService.careTeamAlerts(anyLong(), isNull(), eq(0),
                eq(50))).thenReturn(new PageResponse<>(List.of(), 0, 50, 0, 0));

        for (long id : new long[] { CLINICIAN_ID, CAREGIVER_ID }) {
            as(get("/api/v1/care-team/alerts"), id, roleOf(id)).andExpect(status().isOk());
            verify(alertService).careTeamAlerts(id, null, 0, 50);
        }
        as(get("/api/v1/care-team/alerts"), PATIENT_ID, Role.PATIENT).andExpect(status().isForbidden());
        as(get("/api/v1/care-team/alerts"), ADMIN_ID, Role.ADMIN).andExpect(status().isForbidden());
        as(get("/api/v1/care-team/alerts").param("status", "CLOSED"), CLINICIAN_ID, Role.CLINICIAN)
                .andExpect(status().isBadRequest());
    }

    @Test
    void adminCanListUsers() throws Exception {
        when(userService.searchUsers(null, null, null, 0, 50)).thenReturn(new PageResponse<>(List.of(
                new AdminUserResponse(1L, "DiaMate", "Admin", "admin@diamate.example", Role.ADMIN, true, true,
                        Instant.now(), null)), 0, 50, 1, 1));

        as(get("/api/v1/admin/users"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].email").value("admin@diamate.example"))
                .andExpect(jsonPath("$.items[0].dateOfBirth").doesNotExist())
                .andExpect(jsonPath("$.totalElements").value(1));
    }

    @Test
    void adminSearchPassesTheFiltersThrough() throws Exception {
        when(userService.searchUsers("ayşe", Role.CLINICIAN, false, 1, 20))
                .thenReturn(new PageResponse<>(List.of(), 1, 20, 0, 0));

        as(get("/api/v1/admin/users").param("q", "ayşe").param("role", "CLINICIAN").param("active", "false")
                .param("page", "1").param("size", "20"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isOk());
        verify(userService).searchUsers("ayşe", Role.CLINICIAN, false, 1, 20);
    }

    @Test
    void anUnknownRoleFilterIs400() throws Exception {
        as(get("/api/v1/admin/users").param("role", "DOCTOR"), ADMIN_ID, Role.ADMIN)
                .andExpect(status().isBadRequest());
        verifyNoInteractions(userService);
    }

    // ---------- /care-team/patients: CLINICIAN and CAREGIVER ----------

    @Test
    void patientAndAdminGet403OnCareTeamList() throws Exception {
        as(get("/api/v1/care-team/patients"), PATIENT_ID, Role.PATIENT).andExpect(status().isForbidden());
        as(get("/api/v1/care-team/patients"), ADMIN_ID, Role.ADMIN).andExpect(status().isForbidden());
        verifyNoInteractions(patientService);
    }

    @Test
    void clinicianAndCaregiverGetTheirOwnPatients() throws Exception {
        when(patientService.getCareTeamPatients(anyLong())).thenReturn(List.of(new CareTeamPatientResponse(
                PATIENT_ID, "Demo Patient", "01", true, true, true, true, true, true, false, false)));

        for (long id : new long[] { CLINICIAN_ID, CAREGIVER_ID }) {
            as(get("/api/v1/care-team/patients"), id, roleOf(id))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$[0].patientId").value(PATIENT_ID));
            verify(patientService).getCareTeamPatients(id);
        }
    }

    // ---------- /care-team/patients/summary: the doctor panel's list ----------

    @Test
    void patientAndAdminGet403OnCareTeamSummary() throws Exception {
        as(get("/api/v1/care-team/patients/summary"), PATIENT_ID, Role.PATIENT).andExpect(status().isForbidden());
        as(get("/api/v1/care-team/patients/summary"), ADMIN_ID, Role.ADMIN).andExpect(status().isForbidden());
        verifyNoInteractions(patientService);
    }

    @Test
    void careTeamSummaryIsForTheCallerOver14DaysByDefault() throws Exception {
        when(patientService.getCareTeamSummaries(anyLong(), anyInt())).thenReturn(List.of(
                new CareTeamPatientSummaryResponse(PATIENT_ID, "Demo Patient", "01", false, "TYPE_1", 70, 180, true,
                        false, 245, null, 40L, 190.5, 55.0, 1.0, 44.0, null, true)));

        as(get("/api/v1/care-team/patients/summary"), CLINICIAN_ID, Role.CLINICIAN)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].patientId").value(PATIENT_ID))
                .andExpect(jsonPath("$[0].timeInRangePct").value(55.0))
                .andExpect(jsonPath("$[0].openAlerts").doesNotExist())
                .andExpect(jsonPath("$[0].needsAttention").value(true));
        verify(patientService).getCareTeamSummaries(CLINICIAN_ID, 14);

        as(get("/api/v1/care-team/patients/summary").param("days", "30"), CAREGIVER_ID, Role.CAREGIVER)
                .andExpect(status().isOk());
        verify(patientService).getCareTeamSummaries(CAREGIVER_ID, 30);
    }

    // ---------- /patients/{id}/overview: data-level check in the service ----------

    @Test
    void overviewIsReturnedWhenTheServiceAllowsIt() throws Exception {
        when(patientService.getOverview(CLINICIAN_ID, PATIENT_ID)).thenReturn(new PatientOverviewResponse(
                PATIENT_ID, "Demo Patient", "01", "MALE", 34, "TYPE_1", "PUMP", 70, 180, 96, Instant.now(), 1L));

        as(get("/api/v1/patients/{id}/overview", PATIENT_ID), CLINICIAN_ID, Role.CLINICIAN)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.patientId").value(PATIENT_ID))
                .andExpect(jsonPath("$.lastGlucoseMgdl").value(96));
    }

    @Test
    void overviewWithoutAccessIs404ProblemDetail() throws Exception {
        when(patientService.getOverview(CLINICIAN_ID, 8L)).thenThrow(new ResourceNotFoundException("Patient not found"));

        as(get("/api/v1/patients/{id}/overview", 8L), CLINICIAN_ID, Role.CLINICIAN)
                .andExpect(status().isNotFound())
                .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON))
                .andExpect(jsonPath("$.detail").value("Patient not found"));
    }

    @Test
    void nonNumericPatientIdIs400() throws Exception {
        as(get("/api/v1/patients/abc/overview"), CLINICIAN_ID, Role.CLINICIAN)
                .andExpect(status().isBadRequest());
        verifyNoInteractions(patientService);
    }

    // ---------- helpers ----------

    /** Sends the request with a real token signed by the application's JwtEncoder. */
    private ResultActions as(MockHttpServletRequestBuilder request,
            long userId, Role role) throws Exception {
        return mockMvc.perform(request.header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(userId, role)));
    }

    private String tokenFor(long userId, Role role) {
        User user = new User("First", "Last", LocalDate.of(2000, 1, 15), Gender.OTHER, role, "u" + userId + "@example.com", "hash");
        ReflectionTestUtils.setField(user, "id", userId);
        return new JwtService(jwtEncoder, jwtProperties, Clock.systemUTC()).generateToken(user, java.util.UUID.randomUUID());
    }

    private ResultActions bearer(MockHttpServletRequestBuilder request, String token) throws Exception {
        return mockMvc.perform(request.header(HttpHeaders.AUTHORIZATION, "Bearer " + token));
    }

    /** A token for the patient that is not expired, with the given issuer and role (no role claim when null). */
    private static String signed(JwtEncoder encoder, String issuer, String role) {
        Instant now = Instant.now();
        JwtClaimsSet.Builder claims = JwtClaimsSet.builder()
                .issuer(issuer)
                .subject(String.valueOf(PATIENT_ID))
                .issuedAt(now)
                .expiresAt(now.plusSeconds(3600));
        if (role != null) {
            claims.claim(JwtService.ROLE_CLAIM, role);
        }
        return encoder.encode(JwtEncoderParameters.from(JwsHeader.with(MacAlgorithm.HS256).build(), claims.build()))
                .getTokenValue();
    }

    private static String base64Url(String json) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(json.getBytes(StandardCharsets.UTF_8));
    }

    private static Role roleOf(long id) {
        if (id == ADMIN_ID) {
            return Role.ADMIN;
        }
        if (id == CLINICIAN_ID) {
            return Role.CLINICIAN;
        }
        if (id == CAREGIVER_ID) {
            return Role.CAREGIVER;
        }
        return Role.PATIENT;
    }
}
