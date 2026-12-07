package com.diamate.backend.api.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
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

import com.diamate.backend.api.dto.response.ClinicalEventResponse;
import com.diamate.backend.api.dto.response.ClinicalNoteResponse;
import com.diamate.backend.api.dto.response.ConditionResponse;
import com.diamate.backend.api.dto.response.LabResultResponse;
import com.diamate.backend.api.dto.response.LabTestTypeResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.ScreeningResponse;
import com.diamate.backend.api.dto.response.VitalSignResponse;
import com.diamate.backend.entity.ConditionStatus;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.ScreeningType;
import com.diamate.backend.entity.User;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.JwtProperties;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.CreateResult;
import com.diamate.backend.service.ClinicalEventService;
import com.diamate.backend.service.ClinicalNoteService;
import com.diamate.backend.service.ClinicalSummaryService;
import com.diamate.backend.service.TreatmentPlanService;
import com.diamate.backend.api.dto.response.GlucoseMetricsResponse;
import com.diamate.backend.api.dto.response.TreatmentPlanResponse;
import com.diamate.backend.service.ConditionService;
import com.diamate.backend.service.LabResultService;
import com.diamate.backend.service.LabTestTypeService;
import com.diamate.backend.service.ScreeningService;
import com.diamate.backend.service.VitalSignService;

/**
 * The clinical endpoints (lab results and the lab test catalogue now; later tasks add the other clinical resources).
 * Real SecurityConfig, signed tokens, validation and GlobalExceptionHandler; the services are mocks.
 */
@WebMvcTest(
        controllers = { LabResultController.class, LabTestTypeController.class, VitalSignController.class,
                ScreeningController.class, ClinicalEventController.class, ConditionController.class,
                ClinicalNoteController.class, ClinicalSummaryController.class, TreatmentPlanController.class },
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
class ClinicalWebTest {

    private static final long PATIENT_ID = 5;
    private static final long CLINICIAN_ID = 2;
    private static final long CAREGIVER_ID = 4;
    private static final long ADMIN_ID = 1;
    private static final Instant AT = Instant.parse("2026-10-05T08:30:00Z");

    private static final String LABS_URL = "/api/v1/patients/{patientId}/lab-results";
    private static final String VALID_LAB = """
            {"testType":"LDL","value":120.5,"unit":"mg/dL","takenAt":"2026-10-05T08:30:00Z","notes":"fasting"}""";

    private static final String SCREENINGS_URL = "/api/v1/patients/{patientId}/screenings";
    private static final String EVENTS_URL = "/api/v1/patients/{patientId}/clinical-events";
    private static final String CONDITIONS_URL = "/api/v1/patients/{patientId}/conditions";
    private static final String NOTES_URL = "/api/v1/patients/{patientId}/clinical-notes";
    private static final String VALID_NOTE = """
            {"visitDate":"2026-10-05","noteType":"IN_PERSON","note":"Review"}""";
    private static final String PLAN_URL = "/api/v1/patients/{patientId}/treatment-plan";
    private static final String VALID_PLAN = """
            {"targetGlucoseMin":80,"targetGlucoseMax":130,"targetHba1cPct":7.0,"basalUnitsPerDay":24.5}""";
    private static final String VITALS_URL = "/api/v1/patients/{patientId}/vital-signs";

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtEncoder jwtEncoder;

    @Autowired
    private JwtProperties jwtProperties;

    @MockitoBean
    private LabResultService labResultService;

    @MockitoBean
    private LabTestTypeService labTestTypeService;

    @MockitoBean
    private VitalSignService vitalSignService;

    @MockitoBean
    private ScreeningService screeningService;

    @MockitoBean
    private ClinicalEventService clinicalEventService;

    @MockitoBean
    private ConditionService conditionService;

    @MockitoBean
    private ClinicalNoteService clinicalNoteService;

    @MockitoBean
    private ClinicalSummaryService clinicalSummaryService;

    @MockitoBean
    private TreatmentPlanService treatmentPlanService;

    @MockitoBean
    private UserRepository userRepository;

    @BeforeEach
    void everyAccountIsActive() {
        when(userRepository.findRoleForOpenSession(anyLong(), any(), any()))
                .thenAnswer(call -> Optional.of(roleOf(call.getArgument(0))));
    }

    @Test
    void postLabResultReturns201WithLocation() throws Exception {
        when(labResultService.create(eq(CLINICIAN_ID), eq(Role.CLINICIAN), eq(PATIENT_ID), any()))
                .thenReturn(CreateResult.created(lab(77L)));

        as(post(LABS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_LAB), CLINICIAN_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/patients/5/lab-results/77"))
                .andExpect(jsonPath("$.id").value(77))
                .andExpect(jsonPath("$.source").value("CLINICIAN"))
                .andExpect(jsonPath("$.enteredBy").value(CLINICIAN_ID));
    }

    @Test
    void sameClientUuidAnswers200() throws Exception {
        when(labResultService.create(eq(PATIENT_ID), eq(Role.PATIENT), eq(PATIENT_ID), any()))
                .thenReturn(CreateResult.existing(lab(77L)));

        as(post(LABS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_LAB), PATIENT_ID)
                .andExpect(status().isOk());
    }

    @Test
    void invalidLabBodiesAre400() throws Exception {
        for (String body : List.of(
                """
                {"testType":"","value":1,"takenAt":"2026-10-05T08:30:00Z"}""",
                """
                {"testType":"LDL","value":-1,"takenAt":"2026-10-05T08:30:00Z"}""",
                """
                {"testType":"LDL","value":1234567,"takenAt":"2026-10-05T08:30:00Z"}""",
                """
                {"testType":"LDL","value":1.234,"takenAt":"2026-10-05T08:30:00Z"}""",
                """
                {"testType":"LDL","value":1}""")) {
            as(post(LABS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                    .andExpect(status().isBadRequest());
        }
    }

    @Test
    void adminCannotWriteLabResults() throws Exception {
        as(post(LABS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_LAB), ADMIN_ID)
                .andExpect(status().isForbidden());
    }

    @Test
    void labTestTypesListedForAnyRole() throws Exception {
        when(labTestTypeService.list()).thenReturn(List.of(new LabTestTypeResponse("HBA1C", "HbA1c", "HbA1c",
                "GLYCEMIC", "%", null, new BigDecimal("7"), null)));

        for (long userId : new long[] { PATIENT_ID, CLINICIAN_ID, CAREGIVER_ID, ADMIN_ID }) {
            as(get("/api/v1/lab-test-types"), userId)
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$[0].code").value("HBA1C"))
                    .andExpect(jsonPath("$[0].defaultUnit").value("%"));
        }
        mockMvc.perform(get("/api/v1/lab-test-types")).andExpect(status().isUnauthorized());
    }

    @Test
    void postVitalSignOutOfRangeIs400() throws Exception {
        for (String body : List.of(
                """
                {"measuredAt":"2026-10-05T08:30:00Z","systolicMmhg":400,"diastolicMmhg":80}""",
                """
                {"measuredAt":"2026-10-05T08:30:00Z","systolicMmhg":120,"diastolicMmhg":20}""",
                """
                {"measuredAt":"2026-10-05T08:30:00Z","heartRateBpm":10}""",
                """
                {"measuredAt":"2026-10-05T08:30:00Z","weightKg":1}""",
                """
                {"measuredAt":"2026-10-05T08:30:00Z","waistCm":301}""",
                """
                {"systolicMmhg":120,"diastolicMmhg":80}""")) {
            as(post(VITALS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                    .andExpect(status().isBadRequest());
        }
    }

    @Test
    void postVitalSignReturns201WithLocationAndFromDeviceIsAccepted() throws Exception {
        when(vitalSignService.create(eq(PATIENT_ID), eq(Role.PATIENT), eq(PATIENT_ID), any()))
                .thenReturn(CreateResult.created(vital(88L)));

        as(post(VITALS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(
                """
                {"measuredAt":"2026-10-05T08:30:00Z","systolicMmhg":120,"diastolicMmhg":80,"fromDevice":true}"""),
                PATIENT_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/patients/5/vital-signs/88"))
                .andExpect(jsonPath("$.source").value("DEVICE"))
                .andExpect(jsonPath("$.systolicMmhg").value(120));
    }

    @Test
    void adminCannotWriteVitalSigns() throws Exception {
        as(post(VITALS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(
                """
                {"measuredAt":"2026-10-05T08:30:00Z","heartRateBpm":70}"""), ADMIN_ID)
                .andExpect(status().isForbidden());
    }

    @Test
    void postScreeningInvalidBodyIs400() throws Exception {
        for (String body : List.of(
                """
                {"performedOn":"2026-10-05","result":"NORMAL"}""",
                """
                {"screeningType":"FOOT_EXAM","result":"NORMAL"}""",
                """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05"}""",
                """
                {"screeningType":"HEARING","performedOn":"2026-10-05","result":"NORMAL"}""",
                """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05","result":"FINE"}""",
                """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05","result":"NORMAL","findings":"%s"}""".formatted("x".repeat(2001)),
                """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05","result":"NORMAL","performedByName":"%s"}""".formatted("x".repeat(101)),
                """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05","result":"NORMAL","notes":"%s"}""".formatted("x".repeat(1001)))) {
            as(post(SCREENINGS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                    .andExpect(status().isBadRequest());
        }
    }

    @Test
    void postScreeningReturns201WithLocationAndExistingReturns200() throws Exception {
        String body = """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05","result":"NORMAL"}""";
        when(screeningService.create(eq(PATIENT_ID), eq(Role.PATIENT), eq(PATIENT_ID), any()))
                .thenReturn(CreateResult.created(screening(77L)), CreateResult.existing(screening(77L)));

        as(post(SCREENINGS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/patients/5/screenings/77"))
                .andExpect(jsonPath("$.screeningType").value("FOOT_EXAM"))
                .andExpect(jsonPath("$.source").value("CLINICIAN"));
        as(post(SCREENINGS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                .andExpect(status().isOk());
    }

    @Test
    void listScreeningsPassesTheTypeFilter() throws Exception {
        when(screeningService.list(eq(PATIENT_ID), eq(PATIENT_ID), eq(ScreeningType.FOOT_EXAM), any(), any(), eq(0),
                eq(50))).thenReturn(new PageResponse<>(List.of(screening(77L)), 0, 50, 1, 1));

        as(get(SCREENINGS_URL + "?screeningType=FOOT_EXAM", PATIENT_ID), PATIENT_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].id").value(77));
    }

    @Test
    void adminCannotWriteScreenings() throws Exception {
        as(post(SCREENINGS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(
                """
                {"screeningType":"FOOT_EXAM","performedOn":"2026-10-05","result":"NORMAL"}"""), ADMIN_ID)
                .andExpect(status().isForbidden());
    }

    @Test
    void postClinicalEventInvalidBodyIs400() throws Exception {
        for (String body : List.of(
                """
                {"eventType":"DKA","occurredAt":"2026-10-05T08:30:00Z"}""",
                """
                {"occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false}""",
                """
                {"eventType":"DKA","requiredAssistance":false}""",
                """
                {"eventType":"COVID","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false}""",
                """
                {"eventType":"DKA","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false,"glucoseValueMgdl":9}""",
                """
                {"eventType":"DKA","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false,"glucoseValueMgdl":1501}""",
                """
                {"eventType":"DKA","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false,"hospitalName":"%s"}""".formatted("x".repeat(151)),
                """
                {"eventType":"DKA","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false,"notes":"%s"}""".formatted("x".repeat(1001)))) {
            as(post(EVENTS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                    .andExpect(status().isBadRequest());
        }
    }

    @Test
    void postClinicalEventReturns201WithLocationAndExistingReturns200() throws Exception {
        String body = """
                {"eventType":"SEVERE_HYPOGLYCEMIA","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":true,"glucoseValueMgdl":40}""";
        when(clinicalEventService.create(eq(PATIENT_ID), eq(Role.PATIENT), eq(PATIENT_ID), any()))
                .thenReturn(CreateResult.created(event(66L)), CreateResult.existing(event(66L)));

        as(post(EVENTS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/patients/5/clinical-events/66"))
                .andExpect(jsonPath("$.eventType").value("SEVERE_HYPOGLYCEMIA"))
                .andExpect(jsonPath("$.requiredAssistance").value(true));
        as(post(EVENTS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                .andExpect(status().isOk());
    }

    @Test
    void adminCannotWriteClinicalEvents() throws Exception {
        as(post(EVENTS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(
                """
                {"eventType":"DKA","occurredAt":"2026-10-05T08:30:00Z","requiredAssistance":false}"""), ADMIN_ID)
                .andExpect(status().isForbidden());
    }

    @Test
    void postConditionInvalidBodyIs400() throws Exception {
        for (String body : List.of(
                """
                {"name":"Penicillin"}""",
                """
                {"kind":"ALLERGY"}""",
                """
                {"kind":"ALLERGY","name":"  "}""",
                """
                {"kind":"ALLERGY","name":"%s"}""".formatted("x".repeat(151)),
                """
                {"kind":"INFECTION","name":"x"}""",
                """
                {"kind":"COMORBIDITY","conditionCode":"GOUT","name":"x"}""",
                """
                {"kind":"ALLERGY","name":"x","status":"GONE"}""",
                """
                {"kind":"ALLERGY","name":"x","notes":"%s"}""".formatted("x".repeat(1001)))) {
            as(post(CONDITIONS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                    .andExpect(status().isBadRequest());
        }
    }

    @Test
    void postConditionReturns201WithLocationAndExistingReturns200() throws Exception {
        String body = """
                {"kind":"ALLERGY","name":"Penicillin"}""";
        when(conditionService.create(eq(PATIENT_ID), eq(Role.PATIENT), eq(PATIENT_ID), any()))
                .thenReturn(CreateResult.created(condition(55L)), CreateResult.existing(condition(55L)));

        as(post(CONDITIONS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/patients/5/conditions/55"))
                .andExpect(jsonPath("$.kind").value("ALLERGY"))
                .andExpect(jsonPath("$.status").value("ACTIVE"));
        as(post(CONDITIONS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), PATIENT_ID)
                .andExpect(status().isOk());
    }

    @Test
    void listConditionsPassesTheStatusFilter() throws Exception {
        when(conditionService.list(eq(PATIENT_ID), eq(PATIENT_ID), eq(ConditionStatus.ACTIVE), eq(0), eq(50)))
                .thenReturn(new PageResponse<>(List.of(condition(55L)), 0, 50, 1, 1));

        as(get(CONDITIONS_URL + "?status=ACTIVE", PATIENT_ID), PATIENT_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].id").value(55));
    }

    @Test
    void adminCannotWriteConditions() throws Exception {
        as(post(CONDITIONS_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(
                """
                {"kind":"ALLERGY","name":"Penicillin"}"""), ADMIN_ID)
                .andExpect(status().isForbidden());
    }

    @Test
    void postClinicalNoteByClinicianReturns201WithLocation() throws Exception {
        when(clinicalNoteService.create(eq(CLINICIAN_ID), eq(PATIENT_ID), any())).thenReturn(note(44L));

        as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_NOTE), CLINICIAN_ID)
                .andExpect(status().isCreated())
                .andExpect(header().string(HttpHeaders.LOCATION, "http://localhost/api/v1/patients/5/clinical-notes/44"))
                .andExpect(jsonPath("$.noteType").value("IN_PERSON"))
                .andExpect(jsonPath("$.enteredBy").value(CLINICIAN_ID));
    }

    @Test
    void patientCannotPostClinicalNote() throws Exception {
        as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_NOTE), PATIENT_ID)
                .andExpect(status().isForbidden());
        verifyNoInteractions(clinicalNoteService);
    }

    @Test
    void patientAndCaregiverCannotPutClinicalNote() throws Exception {
        for (long userId : new long[] { PATIENT_ID, CAREGIVER_ID }) {
            as(put(NOTES_URL + "/44", PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_NOTE), userId)
                    .andExpect(status().isForbidden());
        }
        verifyNoInteractions(clinicalNoteService);
    }

    @Test
    void patientDeleteOfClinicalNoteIsNotBlockedByTheRoleFilter() throws Exception {
        as(delete(NOTES_URL + "/44", PATIENT_ID), PATIENT_ID).andExpect(status().isNoContent());
        verify(clinicalNoteService).delete(PATIENT_ID, PATIENT_ID, 44L);
    }

    @Test
    void caregiverAndAdminCannotDeleteClinicalNote() throws Exception {
        for (long userId : new long[] { CAREGIVER_ID, ADMIN_ID }) {
            as(delete(NOTES_URL + "/44", PATIENT_ID), userId).andExpect(status().isForbidden());
        }
        verifyNoInteractions(clinicalNoteService);
    }

    @Test
    void postClinicalNoteInvalidBodyIs400() throws Exception {
        for (String body : List.of(
                """
                {"noteType":"PHONE","note":"x"}""",
                """
                {"visitDate":"2026-10-05","note":"x"}""",
                """
                {"visitDate":"2026-10-05","noteType":"PHONE"}""",
                """
                {"visitDate":"2026-10-05","noteType":"PHONE","note":"   "}""",
                """
                {"visitDate":"2026-10-05","noteType":"LETTER","note":"x"}""",
                """
                {"visitDate":"2026-10-05","noteType":"PHONE","note":"%s"}""".formatted("x".repeat(10001)))) {
            as(post(NOTES_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), CLINICIAN_ID)
                    .andExpect(status().isBadRequest());
        }
    }

    @Test
    void listClinicalNotesIsOpenToThePatient() throws Exception {
        when(clinicalNoteService.list(eq(PATIENT_ID), eq(PATIENT_ID), any(), any(), eq(0), eq(50)))
                .thenReturn(new PageResponse<>(List.of(note(44L)), 0, 50, 1, 1));

        as(get(NOTES_URL, PATIENT_ID), PATIENT_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].id").value(44));
    }

    // ---------- helpers ----------

    private static ConditionResponse condition(long id) {
        return new ConditionResponse(id, PATIENT_ID, "ALLERGY", null, "Penicillin", "ACTIVE", null, null, "MANUAL",
                PATIENT_ID, AT, AT);
    }

    @Test
    void patientCannotPutTreatmentPlan() throws Exception {
        as(put(PLAN_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_PLAN), PATIENT_ID)
                .andExpect(status().isForbidden());
        verifyNoInteractions(treatmentPlanService);
    }

    @Test
    void clinicianPutTreatmentPlanReturns200WithThePlan() throws Exception {
        when(treatmentPlanService.replace(eq(CLINICIAN_ID), eq(PATIENT_ID), any())).thenReturn(plan(9L));

        as(put(PLAN_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(VALID_PLAN), CLINICIAN_ID)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(9))
                .andExpect(jsonPath("$.isActive").value(true))
                .andExpect(jsonPath("$.clinicianId").value(CLINICIAN_ID));
    }

    @Test
    void invalidTreatmentPlanBodiesAre400() throws Exception {
        for (String body : List.of(
                "{\"targetGlucoseMin\":39}",
                "{\"targetGlucoseMax\":401}",
                "{\"targetHba1cPct\":4.9}",
                "{\"targetHba1cPct\":7.05}",
                "{\"carbRatioGPerUnit\":0.9}",
                "{\"carbRatioGPerUnit\":10.25}",
                "{\"correctionFactorMgdlPerUnit\":501}",
                "{\"basalUnitsPerDay\":300.01}",
                "{\"basalUnitsPerDay\":10.123}",
                "{\"basalUnitsPerDay\":-1}",
                "{\"prescribedInsulin\":\"" + "x".repeat(201) + "\"}",
                "{\"notes\":\"" + "x".repeat(2001) + "\"}")) {
            as(put(PLAN_URL, PATIENT_ID).contentType(MediaType.APPLICATION_JSON).content(body), CLINICIAN_ID)
                    .andExpect(status().isBadRequest());
        }
        verifyNoInteractions(treatmentPlanService);
    }

    @Test
    void getTreatmentPlanAndGlucoseMetricsAreOpenToThePatient() throws Exception {
        when(treatmentPlanService.getActive(PATIENT_ID, PATIENT_ID)).thenReturn(plan(9L));
        when(clinicalSummaryService.glucoseMetrics(PATIENT_ID, PATIENT_ID))
                .thenReturn(GlucoseMetricsResponse.empty());

        as(get(PLAN_URL, PATIENT_ID), PATIENT_ID).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(9));
        as(get("/api/v1/patients/{patientId}/glucose-metrics", PATIENT_ID), PATIENT_ID)
                .andExpect(status().isOk()).andExpect(jsonPath("$.readings").value(0));
    }

    private static TreatmentPlanResponse plan(long id) {
        return new TreatmentPlanResponse(id, CLINICIAN_ID, 80, 130, new BigDecimal("7.0"), null, null,
                new BigDecimal("24.50"), null, null, LocalDate.parse("2026-10-05"), null, true, AT, AT);
    }

    private static ClinicalNoteResponse note(long id) {
        return new ClinicalNoteResponse(id, PATIENT_ID, LocalDate.parse("2026-10-05"), "IN_PERSON", "Review", null,
                CLINICIAN_ID, AT, AT);
    }

    private static ScreeningResponse screening(long id) {
        return new ScreeningResponse(id, PATIENT_ID, "FOOT_EXAM", LocalDate.parse("2026-10-05"), "NORMAL", null, null,
                null, "CLINICIAN", CLINICIAN_ID, null, AT, AT);
    }

    private static ClinicalEventResponse event(long id) {
        return new ClinicalEventResponse(id, PATIENT_ID, "SEVERE_HYPOGLYCEMIA", AT, null, true, 40, null, "MANUAL",
                PATIENT_ID, null, AT, AT);
    }

    private static VitalSignResponse vital(long id) {
        return new VitalSignResponse(id, PATIENT_ID, AT, 120, 80, null, null, null, "DEVICE", PATIENT_ID, null, AT, AT);
    }

    private static LabResultResponse lab(long id) {
        return new LabResultResponse(id, PATIENT_ID, "LDL", new BigDecimal("120.50"), "mg/dL", AT, "fasting",
                "CLINICIAN", CLINICIAN_ID, AT, AT);
    }

    private ResultActions as(MockHttpServletRequestBuilder request, long userId) throws Exception {
        return mockMvc.perform(request.header(HttpHeaders.AUTHORIZATION, "Bearer " + tokenFor(userId, roleOf(userId))));
    }

    private String tokenFor(long userId, Role role) {
        User user = new User("First", "Last", LocalDate.of(2000, 1, 15), Gender.OTHER, role, "u" + userId + "@example.com", "hash");
        ReflectionTestUtils.setField(user, "id", userId);
        return new JwtService(jwtEncoder, jwtProperties, Clock.systemUTC()).generateToken(user, java.util.UUID.randomUUID());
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
