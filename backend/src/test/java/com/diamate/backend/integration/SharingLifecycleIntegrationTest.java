package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.diamate.backend.ai.AiAnalysis;
import com.diamate.backend.ai.AiClient;
import com.diamate.backend.api.dto.request.LoginRequest;
import com.diamate.backend.entity.Role;

/**
 * The whole sharing lifecycle over HTTP, with the real security chain, the real fn_can_access and the real audit_logs
 * table (final checklist 2-4): nobody but the patient sees the data before sharing; after the invitation is accepted
 * the member sees exactly the shared types, the AI analyses included; a permission change and a revoke apply on the
 * very next request with the same access token; every step is in the audit log. Only the FastAPI client is mocked,
 * so an allowed AI analysis answers 200 and a refused one shows that the backend stopped it before calling the
 * service.
 */
@AutoConfigureMockMvc
class SharingLifecycleIntegrationTest extends PostgresIntegrationTest {

    private static final String[] AI_ANALYSES = { "summary", "anomaly", "data-quality", "drift", "prediction" };

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JdbcTemplate jdbc;

    @MockitoBean
    private AiClient aiClient;

    @Test
    void shareChangeAndRevokeApplyAtOnceToTheLogsAndTheAiAnalysesAndAreAudited() throws Exception {
        when(aiClient.patientAnalysis(any(AiAnalysis.class), any())).thenReturn(Map.of("status", "SUCCESS"));

        String patientEmail = email("Pat");
        String doctorEmail = email("Doc");
        String strangerEmail = email("Stranger");
        long patient = registerAs("Pat", Role.PATIENT, patientEmail);
        long doctor = registerAs("Doc", Role.CLINICIAN, doctorEmail);
        registerAs("Stranger", Role.CAREGIVER, strangerEmail);
        String patientToken = login(patientEmail);
        String doctorToken = login(doctorEmail);
        String strangerToken = login(strangerEmail);

        String glucose = "/api/v1/patients/" + patient + "/glucose-logs";
        String meals = "/api/v1/patients/" + patient + "/meal-logs";
        String reading = """
                {"glucoseValue": 142, "measurementTime": "%s"}""".formatted(Instant.now().minus(1, ChronoUnit.HOURS));
        expect(post(glucose).contentType(MediaType.APPLICATION_JSON).content(reading), patientToken, 201);
        expect(post(glucose).contentType(MediaType.APPLICATION_JSON).content("""
                {"glucoseValue": 118, "measurementTime": "%s"}""".formatted(Instant.now().minus(3, ChronoUnit.HOURS))),
                patientToken, 201); // the analyses need at least 2 readings

        // 1. Before sharing: only the patient. Others get 404 (not 403), also for the AI analyses.
        expect(get(glucose), patientToken, 200);
        expect(get(glucose), doctorToken, 404);
        expectAi(patient, doctorToken, 404);
        expectAi(patient, strangerToken, 404);

        // 2. A pending invitation gives no access yet.
        long relationship = inviteId(patientToken, """
                {"memberEmail": "%s", "canViewGlucose": true, "canViewReports": true, "canViewMeals": false,
                 "canViewMedications": false, "canViewActivity": false, "canReceiveAlerts": false}"""
                .formatted(doctorEmail)); // a flag left out would be shared (column defaults)
        expect(get(glucose), doctorToken, 404);
        expectAi(patient, doctorToken, 404);

        // Only the invited member can accept, and only the patient can change or see the permissions.
        expect(post("/api/v1/care-relationships/" + relationship + "/accept"), strangerToken, 404);
        expect(patch("/api/v1/care-relationships/" + relationship).contentType(MediaType.APPLICATION_JSON)
                .content("{\"canViewMeals\": true}"), doctorToken, 403);

        // 3. Accepted: glucose and the five analyses (reports + glucose), but not meals; the member cannot write.
        expect(post("/api/v1/care-relationships/" + relationship + "/accept"), doctorToken, 200);
        expect(get(glucose), doctorToken, 200);
        expectAi(patient, doctorToken, 200);
        expect(get(meals), doctorToken, 404);
        expect(post(glucose).contentType(MediaType.APPLICATION_JSON).content(reading), doctorToken, 403);
        expect(get(glucose), strangerToken, 404);

        // 4. The patient stops sharing reports: the analyses close on the next request with the same token, the
        //    glucose logs stay open.
        expect(patch("/api/v1/care-relationships/" + relationship).contentType(MediaType.APPLICATION_JSON)
                .content("{\"canViewReports\": false}"), patientToken, 200);
        expectAi(patient, doctorToken, 404);
        expect(get(glucose), doctorToken, 200);

        // ...and turns them back on.
        expect(patch("/api/v1/care-relationships/" + relationship).contentType(MediaType.APPLICATION_JSON)
                .content("{\"canViewReports\": true}"), patientToken, 200);
        expectAi(patient, doctorToken, 200);

        // 5. Revoked: everything closes at once with the same token; accepting again does not bring it back.
        expect(delete("/api/v1/care-relationships/" + relationship), patientToken, 204);
        expect(get(glucose), doctorToken, 404);
        expectAi(patient, doctorToken, 404);
        expect(post("/api/v1/care-relationships/" + relationship + "/accept"), doctorToken, 409);
        expect(get(glucose), doctorToken, 404);

        // 6. Audit log: every sharing step, the allowed and the refused reads of the doctor (AI analyses included).
        assertThat(count(patient, patient, "CARE_INVITED", true)).isEqualTo(1);
        assertThat(count(doctor, patient, "CARE_ACCEPTED", true)).isEqualTo(1);
        assertThat(count(patient, patient, "CARE_PERMISSIONS_CHANGED", true)).isEqualTo(2);
        assertThat(count(patient, patient, "CARE_REVOKED", true)).isEqualTo(1);
        // allowed: glucose twice + 2 rounds of the 5 analyses, each a read of reports and of glucose
        assertThat(count(doctor, patient, "VIEW_PATIENT_DATA", true)).isEqualTo(2 + 2 * AI_ANALYSES.length * 2);
        // refused: glucose 4 times, meals once, 4 rounds of the 5 analyses (stopped at "reports")
        assertThat(count(doctor, patient, "VIEW_PATIENT_DATA", false)).isEqualTo(4 + 1 + 4 * AI_ANALYSES.length);
        // the meals and activities that the analyses left out are not refused reads: the doctor never asked
        assertThat(jdbc.queryForObject("""
                select count(*) from audit_logs where user_id = ? and patient_id = ? and success = false
                and entity_type in ('MEAL_LOGS', 'ACTIVITY_LOGS')""", Long.class, doctor, patient)).isEqualTo(1L);
        // the two wrong-role requests (PATCH of the permissions, POST of a reading) are security events
        assertThat(jdbc.queryForObject("select count(*) from audit_logs where user_id = ? and action = 'ACCESS_DENIED'",
                Long.class, doctor)).isEqualTo(2L);
    }

    private void expectAi(long patient, String token, int status) throws Exception {
        for (String analysis : AI_ANALYSES) {
            expect(get("/api/v1/ai/patients/" + patient + "/" + analysis), token, status);
        }
    }

    private void expect(MockHttpServletRequestBuilder request, String token, int expectedStatus) throws Exception {
        mvc.perform(request.header("Authorization", "Bearer " + token)).andExpect(status().is(expectedStatus));
    }

    private long inviteId(String patientToken, String body) throws Exception {
        String json = mvc.perform(post("/api/v1/care-relationships").header("Authorization", "Bearer " + patientToken)
                .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return Long.parseLong(json.replaceAll("(?s).*?\"id\"\\s*:\\s*(\\d+).*", "$1"));
    }

    private long registerAs(String firstName, Role role, String memberEmail) {
        return registerWithEmail(firstName, role, memberEmail);
    }

    private String login(String userEmail) {
        return authService.login(new LoginRequest(userEmail, PASSWORD)).accessToken();
    }

    private long count(long actor, long patient, String action, boolean success) {
        Long n = jdbc.queryForObject("""
                select count(*) from audit_logs
                where user_id = ? and patient_id = ? and action = ? and success = ?""",
                Long.class, actor, patient, action, success);
        return n == null ? 0 : n;
    }
}
