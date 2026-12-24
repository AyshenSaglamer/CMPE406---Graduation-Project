package com.diamate.backend.api.controller;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;

import java.time.Clock;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.EnumSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.AbstractMockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.web.bind.annotation.RequestMethod;
import org.springframework.web.servlet.mvc.method.RequestMappingInfo;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;

import com.diamate.backend.api.dto.response.AdminFoodResponse;
import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.AiEntriesResponse;
import com.diamate.backend.api.dto.response.ClinicalNoteResponse;
import com.diamate.backend.api.dto.response.LabDocumentResponse;
import com.diamate.backend.api.dto.response.DependentResponse;
import com.diamate.backend.api.dto.response.ReminderResponse;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.JwtProperties;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.ActivityLogService;
import com.diamate.backend.service.AiEntryService;
import com.diamate.backend.service.AiService;
import com.diamate.backend.service.FoodRecognitionService;
import com.diamate.backend.service.AlertService;
import com.diamate.backend.service.ClinicalEventService;
import com.diamate.backend.service.ClinicalNoteService;
import com.diamate.backend.service.ClinicalSummaryService;
import com.diamate.backend.service.TreatmentPlanService;
import com.diamate.backend.service.ConditionService;
import com.diamate.backend.service.DependentService;
import com.diamate.backend.service.AuditLogService;
import com.diamate.backend.service.AuthService;
import com.diamate.backend.service.PasswordResetService;
import com.diamate.backend.service.FoodCatalogService;
import com.diamate.backend.service.SystemStatusService;
import com.diamate.backend.service.CareRelationshipService;
import com.diamate.backend.service.CreateResult;
import com.diamate.backend.service.GlucoseLogService;
import com.diamate.backend.service.InsulinLogService;
import com.diamate.backend.service.LabDocumentService;
import com.diamate.backend.service.LabResultService;
import com.diamate.backend.service.LabTestTypeService;
import com.diamate.backend.service.MealLogService;
import com.diamate.backend.service.PatientService;
import com.diamate.backend.service.RecommendationService;
import com.diamate.backend.service.ReminderService;
import com.diamate.backend.service.ScreeningService;
import com.diamate.backend.service.VitalSignService;
import com.diamate.backend.service.UserService;

/**
 * The role rules of every endpoint, in one table (the "authorization matrix" of docs/BACKEND_REVIEW.md). Each
 * endpoint is called with a valid body by each of the four roles: an allowed role must get past the role check
 * (anything but 401 / 403; the services are mocks), a role that is not allowed must get 403.
 *
 * Only the role level (@PreAuthorize) is tested here. Which patient a clinician or caregiver may see is decided in the
 * services (fn_can_access, 404 otherwise) and tested there and end to end. The endpoints come from Spring's own list
 * of mappings: a new endpoint without a row in RULES fails this test.
 */
@WebMvcTest(
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
class AuthorizationMatrixTest {

    private static final Set<Role> EVERYONE = EnumSet.of(Role.PATIENT, Role.CLINICIAN, Role.CAREGIVER, Role.ADMIN);
    private static final Set<Role> PATIENT = EnumSet.of(Role.PATIENT);
    private static final Set<Role> ADMIN = EnumSet.of(Role.ADMIN);
    private static final Set<Role> CARE_TEAM = EnumSet.of(Role.CLINICIAN, Role.CAREGIVER);
    private static final Set<Role> CAREGIVER = EnumSet.of(Role.CAREGIVER);
    // Log writes: the patient, or the caregiver who manages a dependent (which patient: HealthDataAccess.checkCanWrite).
    private static final Set<Role> WRITERS = EnumSet.of(Role.PATIENT, Role.CAREGIVER);

    // Clinical writes: anyone but the admin (which patient, and who may change which record: HealthDataAccess).
    private static final Set<Role> CLINICAL_WRITERS = EnumSet.of(Role.PATIENT, Role.CAREGIVER, Role.CLINICIAN);

    // Clinical notes: only the clinician writes them; a patient may also delete one (when the clinician lost clinical
    // write access, decided in the service).
    private static final Set<Role> NOTE_DELETERS = EnumSet.of(Role.PATIENT, Role.CLINICIAN);
    private static final Set<Role> CLINICIAN = EnumSet.of(Role.CLINICIAN);

    private static final String LOGS = "/api/v1/patients/{patientId}/";
    private static final Map<String, Set<Role>> RULES = new TreeMap<>();

    static {
        // Public (no token needed; a token is ignored) and "any logged-in user": every role passes the role check.
        RULES.put("POST /api/v1/auth/register", EVERYONE);
        RULES.put("POST /api/v1/auth/login", EVERYONE);
        RULES.put("POST /api/v1/auth/refresh", EVERYONE);
        RULES.put("POST /api/v1/auth/logout", EVERYONE);
        RULES.put("POST /api/v1/auth/password", EVERYONE);
        RULES.put("POST /api/v1/auth/password/forgot", EVERYONE);
        RULES.put("POST /api/v1/auth/password/reset", EVERYONE);
        RULES.put("GET /api/v1/health", EVERYONE);
        RULES.put("GET /api/v1/users/me", EVERYONE);
        RULES.put("GET /api/v1/patients/{patientId}/overview", EVERYONE);
        for (String log : new String[] { "glucose-logs", "insulin-logs", "meal-logs", "activity-logs" }) {
            RULES.put("GET " + LOGS + log, EVERYONE);
            RULES.put("GET " + LOGS + log + "/{logId}", EVERYONE);
            RULES.put("POST " + LOGS + log, WRITERS);
            RULES.put("PUT " + LOGS + log + "/{logId}", WRITERS);
            RULES.put("DELETE " + LOGS + log + "/{logId}", WRITERS);
        }
        RULES.put("GET /api/v1/lab-test-types", EVERYONE);
        RULES.put("GET " + LOGS + "lab-results", EVERYONE);
        RULES.put("GET " + LOGS + "lab-results/{id}", EVERYONE);
        RULES.put("POST " + LOGS + "lab-results", CLINICAL_WRITERS);
        RULES.put("PUT " + LOGS + "lab-results/{id}", CLINICAL_WRITERS);
        RULES.put("DELETE " + LOGS + "lab-results/{id}", CLINICAL_WRITERS);
        RULES.put("GET " + LOGS + "lab-documents", EVERYONE);
        RULES.put("GET " + LOGS + "lab-documents/{id}/file", EVERYONE);
        RULES.put("POST " + LOGS + "lab-documents", CLINICAL_WRITERS);
        RULES.put("DELETE " + LOGS + "lab-documents/{id}", CLINICAL_WRITERS);
        RULES.put("GET " + LOGS + "vital-signs", EVERYONE);
        RULES.put("GET " + LOGS + "vital-signs/{id}", EVERYONE);
        RULES.put("POST " + LOGS + "vital-signs", CLINICAL_WRITERS);
        RULES.put("PUT " + LOGS + "vital-signs/{id}", CLINICAL_WRITERS);
        RULES.put("DELETE " + LOGS + "vital-signs/{id}", CLINICAL_WRITERS);
        RULES.put("GET " + LOGS + "screenings", EVERYONE);
        RULES.put("GET " + LOGS + "screenings/{id}", EVERYONE);
        RULES.put("POST " + LOGS + "screenings", CLINICAL_WRITERS);
        RULES.put("PUT " + LOGS + "screenings/{id}", CLINICAL_WRITERS);
        RULES.put("DELETE " + LOGS + "screenings/{id}", CLINICAL_WRITERS);
        RULES.put("GET " + LOGS + "clinical-events", EVERYONE);
        RULES.put("GET " + LOGS + "clinical-events/{id}", EVERYONE);
        RULES.put("POST " + LOGS + "clinical-events", CLINICAL_WRITERS);
        RULES.put("PUT " + LOGS + "clinical-events/{id}", CLINICAL_WRITERS);
        RULES.put("DELETE " + LOGS + "clinical-events/{id}", CLINICAL_WRITERS);
        RULES.put("GET " + LOGS + "conditions", EVERYONE);
        RULES.put("GET " + LOGS + "conditions/{id}", EVERYONE);
        RULES.put("POST " + LOGS + "conditions", CLINICAL_WRITERS);
        RULES.put("PUT " + LOGS + "conditions/{id}", CLINICAL_WRITERS);
        RULES.put("DELETE " + LOGS + "conditions/{id}", CLINICAL_WRITERS);
        RULES.put("GET " + LOGS + "clinical-notes", EVERYONE);
        RULES.put("GET " + LOGS + "clinical-notes/{id}", EVERYONE);
        RULES.put("POST " + LOGS + "clinical-notes", CLINICIAN);
        RULES.put("PUT " + LOGS + "clinical-notes/{id}", CLINICIAN);
        RULES.put("DELETE " + LOGS + "clinical-notes/{id}", NOTE_DELETERS);
        RULES.put("GET " + LOGS + "glucose-metrics", EVERYONE);
        RULES.put("GET " + LOGS + "latest-labs", EVERYONE);
        RULES.put("GET " + LOGS + "clinical-summary", EVERYONE);
        RULES.put("GET " + LOGS + "treatment-plan", EVERYONE);
        RULES.put("PUT " + LOGS + "treatment-plan", CLINICIAN);
        RULES.put("GET " + LOGS + "alerts", EVERYONE);
        RULES.put("GET " + LOGS + "alerts/{alertId}", EVERYONE);
        RULES.put("PATCH " + LOGS + "alerts/{alertId}", EVERYONE);
        // Reminders: read like the logs (fn_can_access "medications"), written like the logs (the patient, or the
        // caregiver who manages a dependent).
        RULES.put("GET " + LOGS + "reminders", EVERYONE);
        RULES.put("GET " + LOGS + "reminders/{reminderId}", EVERYONE);
        RULES.put("POST " + LOGS + "reminders", WRITERS);
        RULES.put("PUT " + LOGS + "reminders/{reminderId}", WRITERS);
        RULES.put("DELETE " + LOGS + "reminders/{reminderId}", WRITERS);
        RULES.put("POST " + LOGS + "reminders/{reminderId}/events", WRITERS);
        RULES.put("GET " + LOGS + "reminder-events", EVERYONE);
        RULES.put("POST " + LOGS + "ai-entries", WRITERS);
        // A doctor's notes: read by the patient or a member with "recommend", written by a CLINICIAN with it,
        // marked as read by the patient (which patient / note: RecommendationService, 404 otherwise).
        RULES.put("GET " + LOGS + "recommendations", EVERYONE);
        RULES.put("POST " + LOGS + "recommendations", EnumSet.of(Role.CLINICIAN));
        RULES.put("POST " + LOGS + "recommendations/{recommendationId}/read", PATIENT);
        // The assistant and the meal photo only read text / speech / a photo (nothing saved), so the managing
        // caregiver may use them too.
        RULES.put("POST /api/v1/ai/parse", WRITERS);
        RULES.put("POST /api/v1/ai/voice", WRITERS);
        RULES.put("POST /api/v1/ai/food", WRITERS);
        RULES.put("POST /api/v1/ai/food/nutrition", PATIENT);
        RULES.put("GET /api/v1/ai/food/search", PATIENT);
        // Patient-history analyses: like the log lists, fn_can_access (reports + glucose) decides who sees what.
        for (String analysis : new String[] { "summary", "anomaly", "data-quality", "drift", "prediction" }) {
            RULES.put("GET /api/v1/ai/patients/{patientId}/" + analysis, EVERYONE);
        }
        // Smart Food Memory: the same, with the "meals" permission (+ "glucose" for a meal's response).
        for (String nutrition : new String[] { "nutrition", "nutrition/comparison", "nutrition/weekly",
                "nutrition/patterns", "meals/{mealId}/response" }) {
            RULES.put("GET /api/v1/ai/patients/{patientId}/" + nutrition, EVERYONE);
        }
        RULES.put("POST /api/v1/admin/clinicians", ADMIN);
        RULES.put("GET /api/v1/admin/system", ADMIN);
        RULES.put("GET /api/v1/admin/foods", ADMIN);
        RULES.put("POST /api/v1/admin/foods", ADMIN);
        RULES.put("PUT /api/v1/admin/foods/{foodId}", ADMIN);
        RULES.put("PATCH /api/v1/admin/foods/{foodId}/verification", ADMIN);
        RULES.put("GET /api/v1/admin/users", ADMIN);
        RULES.put("PATCH /api/v1/admin/users/{userId}/status", ADMIN);
        RULES.put("GET /api/v1/care-team/patients", CARE_TEAM);
        RULES.put("GET /api/v1/care-team/patients/summary", CARE_TEAM);
        RULES.put("GET /api/v1/care-team/alerts", CARE_TEAM);
        RULES.put("POST /api/v1/care-team/dependents", CAREGIVER);
        RULES.put("PUT /api/v1/care-team/dependents/{patientId}", CAREGIVER);
        // Care relationships: which one the caller may touch is checked in CareRelationshipService (404 otherwise).
        RULES.put("POST /api/v1/care-relationships", PATIENT);
        RULES.put("GET /api/v1/care-relationships", EVERYONE);
        RULES.put("POST /api/v1/care-relationships/{id}/accept", CARE_TEAM);
        RULES.put("POST /api/v1/care-relationships/{id}/decline", CARE_TEAM);
        RULES.put("PATCH /api/v1/care-relationships/{id}", PATIENT);
        RULES.put("DELETE /api/v1/care-relationships/{id}", EVERYONE);
        // Audit trail: the patient's own access log (another patient's id is a 404 in AuditLogService), ADMIN search.
        RULES.put("GET " + LOGS + "access-log", PATIENT);
        RULES.put("GET /api/v1/admin/audit-logs", ADMIN);
    }

    // Valid bodies, so a request is not stopped by validation (400) before the role check could answer.
    private static final Map<String, String> BODIES = Map.ofEntries(
            Map.entry("POST /api/v1/auth/register", """
                    {"firstName":"Ayse","lastName":"Kaya","email":"a@example.com","password":"Mavi-Deniz-77",
                     "role":"PATIENT","dateOfBirth":"1990-01-01","gender":"FEMALE"}"""),
            Map.entry("POST /api/v1/auth/login", "{\"email\":\"a@example.com\",\"password\":\"Mavi-Deniz-77\"}"),
            Map.entry("POST /api/v1/auth/refresh", "{\"refreshToken\":\"abc\"}"),
            Map.entry("POST /api/v1/auth/logout", "{}"),
            Map.entry("POST /api/v1/auth/password/forgot", "{\"email\":\"a@example.com\"}"),
            Map.entry("POST /api/v1/auth/password/reset",
                    "{\"email\":\"a@example.com\",\"code\":\"123456\",\"newPassword\":\"NewPass456\"}"),
            Map.entry("POST /api/v1/auth/password",
                    "{\"currentPassword\":\"OldPass123\",\"newPassword\":\"NewPass456\"}"),
            Map.entry("glucose-logs", "{\"glucoseValue\":120,\"measurementTime\":\"2026-10-05T08:30:00Z\"}"),
            Map.entry("insulin-logs", "{\"doseUnits\":4,\"administeredAt\":\"2026-10-05T08:30:00Z\"}"),
            Map.entry("meal-logs", "{\"mealType\":\"LUNCH\",\"eatenAt\":\"2026-10-05T08:30:00Z\",\"carbsG\":40}"),
            Map.entry("activity-logs", "{\"activityType\":\"walking\",\"startedAt\":\"2026-10-05T08:30:00Z\"}"),
            Map.entry("lab-results",
                    "{\"testType\":\"LDL\",\"value\":120,\"takenAt\":\"2026-10-05T08:30:00Z\"}"),
            Map.entry("vital-signs", "{\"measuredAt\":\"2026-10-05T08:30:00Z\",\"heartRateBpm\":70}"),
            Map.entry("screenings",
                    "{\"screeningType\":\"FOOT_EXAM\",\"performedOn\":\"2026-10-05\",\"result\":\"NORMAL\"}"),
            Map.entry("clinical-events",
                    "{\"eventType\":\"ER_VISIT\",\"occurredAt\":\"2026-10-05T08:30:00Z\",\"requiredAssistance\":false}"),
            Map.entry("conditions", "{\"kind\":\"ALLERGY\",\"name\":\"Penicillin\"}"),
            Map.entry("clinical-notes",
                    "{\"visitDate\":\"2026-10-05\",\"noteType\":\"IN_PERSON\",\"note\":\"Review\"}"),
            Map.entry("treatment-plan", "{\"targetGlucoseMin\":80,\"targetGlucoseMax\":130}"),
            Map.entry("alerts", "{\"status\":\"ACKNOWLEDGED\"}"),
            Map.entry("recommendations", "{\"message\":\"Keep a 15 g snack at hand.\"}"),
            Map.entry("reminders", "{\"medicationName\":\"Metformin\",\"scheduledTime\":\"08:00\",\"daysOfWeek\":[\"MONDAY\"]}"),
            Map.entry("POST " + LOGS + "reminders/{reminderId}/events",
                    "{\"scheduledFor\":\"2026-10-05T05:00:00Z\",\"status\":\"TAKEN\"}"),
            Map.entry("ai-entries", "{\"entries\":[{\"intent\":\"LOG_GLUCOSE\",\"value\":120}]}"),
            Map.entry("POST /api/v1/ai/parse", "{\"text\":\"my glucose is 120\"}"),
            Map.entry("POST /api/v1/ai/food/nutrition", "{\"items\":[{\"foodCatalogId\":76,\"grams\":150}]}"),
            Map.entry("PATCH /api/v1/admin/users/{userId}/status", "{\"active\":false}"),
            Map.entry("POST /api/v1/admin/foods", "{\"name\":\"menemen\",\"displayName\":\"Menemen\"}"),
            Map.entry("PUT /api/v1/admin/foods/{foodId}", "{\"displayName\":\"Menemen\"}"),
            Map.entry("PATCH /api/v1/admin/foods/{foodId}/verification", "{\"verified\":true}"),
            Map.entry("POST /api/v1/admin/clinicians",
                    "{\"firstName\":\"Ayşe\",\"lastName\":\"Demir\",\"email\":\"dr@example.com\",\"password\":\"TempPass42\"}"),
            Map.entry("POST /api/v1/care-relationships", "{\"memberEmail\":\"dr@example.com\"}"),
            Map.entry("POST /api/v1/care-relationships/{id}/accept", "{}"),
            Map.entry("POST /api/v1/care-relationships/{id}/decline", "{}"),
            Map.entry("PATCH /api/v1/care-relationships/{id}", "{\"canViewMeals\":false}"),
            Map.entry("dependents", """
                    {"firstName":"Can","lastName":"Kaya","dateOfBirth":"2016-04-01","gender":"MALE"}"""));

    private static final Map<Role, Long> USER_IDS = Map.of(Role.ADMIN, 1L, Role.CLINICIAN, 2L, Role.CAREGIVER, 4L,
            Role.PATIENT, 5L);

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    @Qualifier("requestMappingHandlerMapping")
    private RequestMappingHandlerMapping handlerMapping;

    @Autowired
    private JwtEncoder jwtEncoder;

    @Autowired
    private JwtProperties jwtProperties;

    @MockitoBean private AuthService authService;
    @MockitoBean private PasswordResetService passwordResetService;
    @MockitoBean private FoodCatalogService foodCatalogService;
    @MockitoBean private SystemStatusService systemStatusService;
    @MockitoBean private UserService userService;
    @MockitoBean private PatientService patientService;
    @MockitoBean private GlucoseLogService glucoseLogService;
    @MockitoBean private InsulinLogService insulinLogService;
    @MockitoBean private MealLogService mealLogService;
    @MockitoBean private ActivityLogService activityLogService;
    @MockitoBean private AiService aiService;
    @MockitoBean private FoodRecognitionService foodRecognitionService;
    @MockitoBean private AlertService alertService;
    @MockitoBean private AiEntryService aiEntryService;
    @MockitoBean private CareRelationshipService careRelationshipService;
    @MockitoBean private AuditLogService auditLogService;
    @MockitoBean private ReminderService reminderService;
    @MockitoBean private LabResultService labResultService;
    @MockitoBean private LabDocumentService labDocumentService;
    @MockitoBean private LabTestTypeService labTestTypeService;
    @MockitoBean private VitalSignService vitalSignService;
    @MockitoBean private ScreeningService screeningService;
    @MockitoBean private ClinicalEventService clinicalEventService;
    @MockitoBean private ConditionService conditionService;
    @MockitoBean private ClinicalNoteService clinicalNoteService;
    @MockitoBean private ClinicalSummaryService clinicalSummaryService;
    @MockitoBean private TreatmentPlanService treatmentPlanService;
    @MockitoBean private RecommendationService recommendationService;
    @MockitoBean private DependentService dependentService;
    @MockitoBean private UserRepository userRepository;

    @BeforeEach
    void setUp() {
        // Every account is active and still has the role of its token.
        when(userRepository.findRoleForOpenSession(anyLong(), any(), any())).thenAnswer(call -> USER_IDS.entrySet().stream()
                .filter(e -> e.getValue().equals(call.getArgument(0))).map(Map.Entry::getKey).findFirst());
        // The controllers that read the service's answer get one (the others return the mock's null as an empty body).
        when(glucoseLogService.create(anyLong(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(insulinLogService.create(anyLong(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(mealLogService.create(anyLong(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(activityLogService.create(anyLong(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(labResultService.create(anyLong(), any(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(labDocumentService.upload(anyLong(), anyLong(), any(), any())).thenReturn(new LabDocumentResponse(1, 5,
                "lab.pdf", "application/pdf", 10, null, 5L, null));
        when(vitalSignService.create(anyLong(), any(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(screeningService.create(anyLong(), any(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(clinicalEventService.create(anyLong(), any(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(conditionService.create(anyLong(), any(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(clinicalNoteService.create(anyLong(), anyLong(), any())).thenReturn(new ClinicalNoteResponse(1, 5, null,
                "IN_PERSON", "n", null, 2L, null, null));
        when(aiEntryService.save(anyLong(), anyLong(), any())).thenReturn(new AiEntriesResponse(0, List.of()));
        when(reminderService.create(anyLong(), anyLong(), any())).thenReturn(new ReminderResponse(1, 5, null, null,
                null, null, null, List.of(), "UTC", true, 0, null, null, null));
        when(dependentService.create(anyLong(), any())).thenReturn(new DependentResponse(10, "Can", "Kaya", null, null,
                null, 1));
        when(reminderService.reportEvent(anyLong(), anyLong(), anyLong(), any())).thenReturn(CreateResult.existing(null));
        when(authService.createClinician(anyLong(), any())).thenReturn(new AdminUserResponse(43L, "Dr", "Test",
                "dr@example.com", Role.CLINICIAN, true, false, null, null));
        when(foodCatalogService.create(anyLong(), any())).thenReturn(new AdminFoodResponse(300L, "menemen", "Menemen",
                null, null, null, null, null, "admin", false, null, null));
    }

    @Test
    void everyEndpointHasARuleAndEveryRoleGetsWhatTheRuleSays() throws Exception {
        assertThat(endpoints()).as("endpoints without a row in RULES (or rows of endpoints that no longer exist)")
                .isEqualTo(RULES.keySet());

        List<String> wrong = new ArrayList<>();
        for (Map.Entry<String, Set<Role>> rule : RULES.entrySet()) {
            for (Role role : Role.values()) {
                int status = mockMvc.perform(withToken(rule.getKey(), role)).andReturn().getResponse().getStatus();
                boolean allowed = rule.getValue().contains(role);
                boolean passedRoleCheck = status != 401 && status != 403;
                if (allowed != passedRoleCheck) {
                    wrong.add(rule.getKey() + " as " + role + ": " + status + " (expected "
                            + (allowed ? "not 401/403" : "403") + ")");
                } else if (!allowed && status != 403) {
                    wrong.add(rule.getKey() + " as " + role + ": " + status + " (expected 403)");
                }
            }
        }
        assertThat(wrong).as("role rule mismatches").isEmpty();
    }

    /** "METHOD /path" of every controller method; Spring's /error endpoint is left out. */
    private Set<String> endpoints() {
        Set<String> endpoints = new TreeSet<>();
        for (RequestMappingInfo info : handlerMapping.getHandlerMethods().keySet()) {
            for (String path : info.getPatternValues()) {
                if (!path.startsWith("/error")) {
                    for (RequestMethod method : info.getMethodsCondition().getMethods()) {
                        endpoints.add(method.name() + " " + path);
                    }
                }
            }
        }
        return endpoints;
    }

    /** The patient's own id in {patientId}, 9 for any other id, a valid body for POST / PUT / PATCH. */
    private AbstractMockHttpServletRequestBuilder<?> withToken(String endpoint, Role role) {
        String[] methodAndPath = endpoint.split(" ", 2);
        String path = methodAndPath[1].replace("{patientId}", "5").replaceAll("\\{[^}]+}", "9");
        MockHttpServletRequestBuilder request = request(HttpMethod.valueOf(methodAndPath[0]), path)
                .header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(role));
        if (endpoint.equals("POST /api/v1/ai/voice")) {
            // A recording, not JSON: a JSON body would be refused (415) before the role check runs.
            return multipart(path).file(new MockMultipartFile("audio", "r.m4a", "audio/mp4", new byte[] { 1 }))
                    .header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(role));
        }
        if (endpoint.equals("POST /api/v1/ai/food")) {
            // A meal photo, not JSON (same reason).
            return multipart(path).file(new MockMultipartFile("image", "meal.jpg", "image/jpeg", new byte[] { 1 }))
                    .header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(role));
        }
        if (endpoint.equals("POST " + LOGS + "lab-documents")) {
            // A lab report file, not JSON (same reason).
            return multipart(path).file(new MockMultipartFile("file", "lab.pdf", "application/pdf", new byte[] { 1 }))
                    .header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(role));
        }
        if (endpoint.equals("GET /api/v1/ai/food/search")) {
            // q is required: without it every role would get 400 before the role check.
            request.param("q", "pizza");
        }
        if (!methodAndPath[0].equals("GET") && !methodAndPath[0].equals("DELETE")) {
            request.contentType(MediaType.APPLICATION_JSON).content(bodyFor(endpoint));
        }
        return request;
    }

    private static String bodyFor(String endpoint) {
        if (BODIES.containsKey(endpoint)) {
            return BODIES.get(endpoint);
        }
        return BODIES.entrySet().stream()
                .filter(e -> !e.getKey().contains(" ") && endpoint.contains("/" + e.getKey()))
                .map(Map.Entry::getValue).findFirst()
                .orElseThrow(() -> new IllegalStateException("no test body for " + endpoint));
    }

    private String tokenFor(Role role) {
        User user = new User("First", "Last", LocalDate.of(2000, 1, 15), Gender.OTHER, role, "u@example.com", "hash");
        ReflectionTestUtils.setField(user, "id", USER_IDS.get(role));
        return new JwtService(jwtEncoder, jwtProperties, Clock.systemUTC()).generateToken(user, java.util.UUID.randomUUID());
    }
}
