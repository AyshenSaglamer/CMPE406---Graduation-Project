package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.ai.AiAnalysis;
import com.diamate.backend.ai.AiClient;
import com.diamate.backend.ai.FastApiMealResponseRequest;
import com.diamate.backend.ai.FastApiNutritionAnalysisRequest;
import com.diamate.backend.ai.FastApiParseResult;
import com.diamate.backend.ai.FastApiPatientSummaryRequest;
import com.diamate.backend.ai.FastApiVoiceResult;
import com.diamate.backend.api.dto.response.AiParseResponse;
import com.diamate.backend.api.dto.response.AiVoiceResponse;
import com.diamate.backend.entity.ActivityIntensity;
import com.diamate.backend.entity.ActivityLog;
import com.diamate.backend.entity.ActivitySource;
import com.diamate.backend.entity.GlucoseLog;
import com.diamate.backend.entity.GlucoseSource;
import com.diamate.backend.entity.MealLog;
import com.diamate.backend.entity.MealSource;
import com.diamate.backend.entity.MealType;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ActivityLogRepository;
import com.diamate.backend.repository.GlucoseLogRepository;
import com.diamate.backend.repository.MealLogRepository;
import com.diamate.backend.repository.PatientAccessRepository;

@ExtendWith(MockitoExtension.class)
class AiServiceTest {

    private static final long PATIENT = 5;
    private static final long CAREGIVER = 4;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");

    @Mock
    private AiClient aiClient;

    @Mock
    private GlucoseLogRepository glucoseRepository;

    @Mock
    private MealLogRepository mealRepository;

    @Mock
    private ActivityLogRepository activityRepository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private AiService service;

    @BeforeEach
    void setUp() {
        service = new AiService(aiClient, new HealthDataAccess(patientAccessRepository, auditService),
                glucoseRepository, mealRepository, activityRepository, Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @Test
    void entriesOfTheAiServiceArePassedOnAndTheTextIsTrimmed() {
        when(aiClient.parseMultiple("glucose 130 and 6 units of insulin")).thenReturn(new FastApiParseResult("SUCCESS",
                List.of(new FastApiParseResult.Entry("LOG_GLUCOSE", "SUCCESS", 130.0, "mg/dL", null, null),
                        new FastApiParseResult.Entry("LOG_INSULIN", "SUCCESS", 6.0, "units", null, null)),
                null));

        AiParseResponse response = service.parse("  glucose 130 and 6 units of insulin ");

        assertThat(response.status()).isEqualTo("SUCCESS");
        assertThat(response.resultCount()).isEqualTo(2);
        assertThat(response.results()).extracting(AiParseResponse.Entry::intent)
                .containsExactly("LOG_GLUCOSE", "LOG_INSULIN");
    }

    @Test
    void nothingUnderstoodIsAnEmptyList() {
        when(aiClient.parseMultiple("hello")).thenReturn(
                new FastApiParseResult("UNKNOWN", null, "I could not understand the input."));

        AiParseResponse response = service.parse("hello");

        assertThat(response.status()).isEqualTo("UNKNOWN");
        assertThat(response.results()).isEmpty();
        assertThat(response.message()).isEqualTo("I could not understand the input.");
    }

    // ---------- patient summary ----------

    @Test
    void summarySendsTheLast14DaysIncludingMealsWithoutCarbsAndActivitiesWithoutDuration() {
        allow(PATIENT, "glucose", "meals", "activity", "reports");
        when(glucoseRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(glucose(1, 140), glucose(2, 180)));
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(meal(10, new BigDecimal("45")), meal(11, null)));
        when(activityRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(activity(20, new BigDecimal("30")), activity(21, null)));
        when(aiClient.patientAnalysis(eq(AiAnalysis.SUMMARY), any())).thenReturn(Map.of("status", "SUCCESS"));

        Map<String, Object> summary = service.patientSummary(PATIENT, PATIENT, null, null, 70, 180);

        assertThat(summary).containsEntry("status", "SUCCESS");
        ArgumentCaptor<FastApiPatientSummaryRequest> sent = ArgumentCaptor.forClass(FastApiPatientSummaryRequest.class);
        verify(aiClient).patientAnalysis(eq(AiAnalysis.SUMMARY), sent.capture());
        assertThat(sent.getValue().glucoseLogs()).extracting(FastApiPatientSummaryRequest.Glucose::glucoseValue)
                .containsExactly(140, 180);
        // Unknown amounts are sent as null: the AI service leaves them out instead of counting them as zero.
        assertThat(sent.getValue().mealLogs()).extracting(FastApiPatientSummaryRequest.Meal::id)
                .containsExactly(10L, 11L);
        assertThat(sent.getValue().mealLogs().get(1).carbsG()).isNull();
        assertThat(sent.getValue().activityLogs()).extracting(FastApiPatientSummaryRequest.Activity::id)
                .containsExactly(20L, 21L);
        assertThat(sent.getValue().activityLogs().get(1).durationMinutes()).isNull();
        assertThat(sent.getValue().rangeLow()).isEqualTo(70);
        assertThat(sent.getValue().rangeHigh()).isEqualTo(180);
        // Default window of the log lists: 14 days up to now (+ 5 minutes clock tolerance), one bounded page.
        ArgumentCaptor<Instant> from = ArgumentCaptor.forClass(Instant.class);
        ArgumentCaptor<Instant> to = ArgumentCaptor.forClass(Instant.class);
        verify(glucoseRepository).findInRange(eq(PATIENT), from.capture(), to.capture(),
                eq(PageRequest.of(0, AiService.MAX_SUMMARY_RECORDS)));
        assertThat(Duration.between(from.getValue(), to.getValue())).isEqualTo(Duration.ofDays(14));
    }

    @Test
    void careTeamMemberWithoutMealsAndActivityPermissionGetsAGlucoseOnlySummary() {
        // Like the demo caregiver and patient08: glucose (and reports) are shared, meals and activity are not.
        allow(CAREGIVER, "glucose", "reports");
        when(glucoseRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(glucose(1, 140), glucose(2, 180)));
        when(aiClient.patientAnalysis(eq(AiAnalysis.SUMMARY), any())).thenReturn(Map.of("status", "SUCCESS"));

        service.patientSummary(CAREGIVER, PATIENT, null, null, 70, 180);

        ArgumentCaptor<FastApiPatientSummaryRequest> sent = ArgumentCaptor.forClass(FastApiPatientSummaryRequest.class);
        verify(aiClient).patientAnalysis(eq(AiAnalysis.SUMMARY), sent.capture());
        assertThat(sent.getValue().mealLogs()).isEmpty();
        assertThat(sent.getValue().activityLogs()).isEmpty();
        verifyNoInteractions(mealRepository, activityRepository);
        // One audit row per data type that was read. Meals and activities were left out, not refused: no row, so
        // the patient's access log does not show reads the caregiver never attempted.
        verify(auditService).patientDataViewed(CAREGIVER, PATIENT, PatientDataType.REPORTS, true);
        verify(auditService).patientDataViewed(CAREGIVER, PATIENT, PatientDataType.GLUCOSE_LOGS, true);
        verifyNoMoreInteractions(auditService);
    }

    @Test
    void withoutTheReportsPermissionThePatientIsNotFoundEvenWithGlucose() {
        // The patient shares the glucose logs but turned "reports" off: the AI analysis of them is not shared.
        allow(CAREGIVER, "glucose", "meals", "activity");

        assertThatThrownBy(() -> service.patientSummary(CAREGIVER, PATIENT, null, null, 70, 180))
                .isInstanceOf(ResourceNotFoundException.class);

        verifyNoInteractions(glucoseRepository, mealRepository, activityRepository, aiClient);
        verify(auditService).patientDataViewed(CAREGIVER, PATIENT, PatientDataType.REPORTS, false);
    }

    @Test
    void withoutTheGlucosePermissionThePatientIsNotFound() {
        allow(CAREGIVER, "reports");
        assertThatThrownBy(() -> service.patientSummary(CAREGIVER, PATIENT, null, null, 70, 180))
                .isInstanceOf(ResourceNotFoundException.class);

        verifyNoInteractions(glucoseRepository, aiClient);
    }

    @Test
    void fewerThanTwoGlucoseReadingsIsA400AndTheAiServiceIsNotCalled() {
        allow(PATIENT, "glucose", "reports");
        when(glucoseRepository.findInRange(eq(PATIENT), any(), any(), any())).thenReturn(page(glucose(1, 140)));

        assertThatThrownBy(() -> service.patientSummary(PATIENT, PATIENT, null, null, 70, 180))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessageContaining("At least 2 glucose readings");

        verify(aiClient, never()).patientAnalysis(any(), any());
    }

    @Test
    void aRangeOfMoreThan31DaysIsA400() {
        allow(PATIENT, "glucose", "reports");

        assertThatThrownBy(() -> service.patientSummary(PATIENT, PATIENT, NOW.minus(Duration.ofDays(32)), NOW, 70, 180))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessage("An analysis covers at most 31 days");

        verifyNoInteractions(glucoseRepository, aiClient);
    }

    @Test
    void moreRecordsThanFitInOneRequestIsA400() {
        allow(PATIENT, "glucose", "reports");
        when(glucoseRepository.findInRange(eq(PATIENT), any(), any(), any())).thenReturn(
                new PageImpl<>(List.of(glucose(1, 140), glucose(2, 150)), PageRequest.of(0, 2), 3));

        assertThatThrownBy(() -> service.patientSummary(PATIENT, PATIENT, null, null, 70, 180))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessageContaining("Too many records");

        verify(aiClient, never()).patientAnalysis(any(), any());
    }

    @Test
    void targetRangeIsCheckedBeforeAnythingIsLoaded() {
        allow(PATIENT, "glucose", "reports");

        assertThatThrownBy(() -> service.patientSummary(PATIENT, PATIENT, null, null, 180, 70))
                .isInstanceOf(InvalidFieldException.class).hasMessage("rangeLow must be lower than rangeHigh");
        assertThatThrownBy(() -> service.patientSummary(PATIENT, PATIENT, null, null, 0, 180))
                .isInstanceOf(InvalidFieldException.class).hasMessage("rangeLow must be between 10 and 600 mg/dL");
        assertThatThrownBy(() -> service.patientSummary(PATIENT, PATIENT, null, null, 70, Double.NaN))
                .isInstanceOf(InvalidFieldException.class).hasMessage("rangeHigh must be between 10 and 600 mg/dL");

        verifyNoInteractions(glucoseRepository, aiClient);
    }

    // ---------- helpers ----------

    /** viewer may see these permissions of PATIENT (fn_can_access), nothing else. */
    // ---------- the other analyses share the summary's rules ----------

    @ParameterizedTest
    @EnumSource(AiAnalysis.class)
    void everyAnalysisSendsTheSameHistoryToItsOwnAddress(AiAnalysis analysis) {
        allow(CAREGIVER, "glucose", "reports", "meals");
        when(glucoseRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(glucose(1, 140), glucose(2, 180)));
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any())).thenReturn(page(meal(10, null)));
        when(aiClient.patientAnalysis(eq(analysis), any())).thenReturn(Map.of("status", "SUCCESS"));

        assertThat(service.patientAnalysis(analysis, CAREGIVER, PATIENT, null, null, 70, 180))
                .containsEntry("status", "SUCCESS");

        ArgumentCaptor<FastApiPatientSummaryRequest> sent = ArgumentCaptor.forClass(FastApiPatientSummaryRequest.class);
        verify(aiClient).patientAnalysis(eq(analysis), sent.capture());
        assertThat(sent.getValue().glucoseLogs()).hasSize(2);
        assertThat(sent.getValue().mealLogs()).hasSize(1);
        assertThat(sent.getValue().activityLogs()).isEmpty(); // no activity permission
        verifyNoInteractions(activityRepository);
    }

    @ParameterizedTest
    @EnumSource(AiAnalysis.class)
    void noAnalysisWithoutTheReportsPermission(AiAnalysis analysis) {
        allow(CAREGIVER, "glucose", "meals", "activity");

        assertThatThrownBy(() -> service.patientAnalysis(analysis, CAREGIVER, PATIENT, null, null, 70, 180))
                .isInstanceOf(ResourceNotFoundException.class);
        verifyNoInteractions(aiClient, glucoseRepository);
        verify(auditService).patientDataViewed(CAREGIVER, PATIENT, PatientDataType.REPORTS, false);
    }

    @ParameterizedTest
    @EnumSource(AiAnalysis.class)
    void everyAnalysisHasTheSameWindowLimit(AiAnalysis analysis) {
        allow(PATIENT, "glucose", "reports");

        assertThatThrownBy(() -> service.patientAnalysis(analysis, PATIENT, PATIENT, NOW.minus(Duration.ofDays(32)),
                NOW, 70, 180))
                .isInstanceOfSatisfying(InvalidFieldException.class, e -> assertThat(e.getField()).isEqualTo("from"));
        verifyNoInteractions(aiClient);
    }

    // ---------- voice ----------

    @Test
    void voiceAnswerHasTheTranscriptAndTheEntries() {
        when(aiClient.parseVoice(any(), eq("recording.m4a"), eq(MediaType.parseMediaType("audio/mp4"))))
                .thenReturn(new FastApiVoiceResult("SUCCESS", "my glucose is 145", List.of(
                        new FastApiParseResult.Entry("LOG_GLUCOSE", "SUCCESS", 145.0, "mg/dL", null, null)), null));

        AiVoiceResponse answer = service.parseVoice(
                new MockMultipartFile("audio", "Kayıt 1.M4A", "application/octet-stream", new byte[] { 1, 2 }));

        assertThat(answer.transcript()).isEqualTo("my glucose is 145");
        assertThat(answer.resultCount()).isEqualTo(1);
        assertThat(answer.results().get(0).value()).isEqualTo(145.0);
        verifyNoInteractions(patientAccessRepository, auditService); // nothing about a patient's data is read
    }

    @Test
    void aBadRecordingNeverReachesTheAiService() {
        for (MockMultipartFile bad : List.of(
                new MockMultipartFile("audio", "a.m4a", "audio/mp4", new byte[0]),
                new MockMultipartFile("audio", "a.txt", "audio/mp4", new byte[] { 1 }),
                new MockMultipartFile("audio", "no-extension", "audio/mp4", new byte[] { 1 }),
                new MockMultipartFile("audio", "a.m4a", "image/png", new byte[] { 1 }),
                new MockMultipartFile("audio", "a.m4a", "audio/mp4", new byte[(int) AudioFile.MAX_BYTES + 1]))) {
            assertThatThrownBy(() -> service.parseVoice(bad))
                    .isInstanceOfSatisfying(InvalidFieldException.class,
                            e -> assertThat(e.getField()).isEqualTo("audio"));
        }
        verifyNoInteractions(aiClient);
    }

    @Test
    void theTypeComesFromTheExtensionAndTheNameIsNotPassedOn() {
        for (String[] accepted : new String[][] { { "x.wav", "audio/wav" }, { "x.MP3", "audio/mpeg" },
                { "x.webm", "video/webm" }, { "x.ogg", "" }, { "../../etc/x.m4a", "audio/x-m4a; codecs=aac" } }) {
            AudioFile file = AudioFile.check(new MockMultipartFile("audio", accepted[0],
                    accepted[1].isEmpty() ? null : accepted[1], new byte[] { 1 }));
            assertThat(file.filename()).matches("recording\\.(wav|mp3|webm|ogg|m4a)");
            assertThat(file.contentType().getType()).isEqualTo("audio");
        }
    }

    // ---------- Smart Food Memory ----------

    @Test
    void nutritionSendsTheLastPeriodDaysWithEveryAmount() {
        allow(PATIENT, "meals");
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(meal(10, "45", "520", "21.5", "18"), meal(11, null, null, null, null)));
        when(aiClient.nutritionAnalysis(any())).thenReturn(Map.of("status", "SUCCESS"));

        assertThat(service.nutritionAnalysis(PATIENT, PATIENT, null, null, 3)).containsEntry("status", "SUCCESS");

        ArgumentCaptor<FastApiNutritionAnalysisRequest> sent =
                ArgumentCaptor.forClass(FastApiNutritionAnalysisRequest.class);
        verify(aiClient).nutritionAnalysis(sent.capture());
        assertThat(sent.getValue().periodDays()).isEqualTo(3);
        FastApiNutritionAnalysisRequest.Meal first = sent.getValue().mealLogs().get(0);
        assertThat(first.carbsG()).isEqualByComparingTo("45");
        assertThat(first.caloriesKcal()).isEqualByComparingTo("520");
        assertThat(first.proteinG()).isEqualByComparingTo("21.5");
        assertThat(first.fatG()).isEqualByComparingTo("18");
        // Unknown amounts stay null: the AI service reports them as incomplete instead of counting zero.
        assertThat(sent.getValue().mealLogs().get(1).caloriesKcal()).isNull();
        ArgumentCaptor<Instant> from = ArgumentCaptor.forClass(Instant.class);
        ArgumentCaptor<Instant> to = ArgumentCaptor.forClass(Instant.class);
        verify(mealRepository).findInRange(eq(PATIENT), from.capture(), to.capture(), any());
        // Three whole calendar days, today (5 October) included, the same days the AI service lists.
        assertThat(from.getValue()).isEqualTo(Instant.parse("2026-10-03T00:00:00Z"));
        assertThat(to.getValue()).isEqualTo(Instant.parse("2026-10-06T00:00:00Z"));
        assertThat(sent.getValue().periodEnd()).isEqualTo("2026-10-05");
    }

    @Test
    void anExplicitRangeEndsOnItsLatestMeal() {
        allow(PATIENT, "meals");
        Instant from = NOW.minus(Duration.ofDays(20));
        Instant to = NOW.minus(Duration.ofDays(10));
        when(mealRepository.findInRange(eq(PATIENT), eq(from), eq(to), any()))
                .thenReturn(page(meal(10, "45", null, null, null)));

        service.nutritionAnalysis(PATIENT, PATIENT, from, to, 7);

        ArgumentCaptor<FastApiNutritionAnalysisRequest> sent =
                ArgumentCaptor.forClass(FastApiNutritionAnalysisRequest.class);
        verify(aiClient).nutritionAnalysis(sent.capture());
        assertThat(sent.getValue().periodEnd()).isNull();
    }

    @ParameterizedTest
    @org.junit.jupiter.params.provider.ValueSource(ints = { 0, 1, 5, 14 })
    void nutritionPeriodsAreThreeOrSevenDays(int periodDays) {
        allow(PATIENT, "meals");

        assertThatThrownBy(() -> service.nutritionAnalysis(PATIENT, PATIENT, null, null, periodDays))
                .isInstanceOf(InvalidFieldException.class);
        assertThatThrownBy(() -> service.nutritionPatterns(PATIENT, PATIENT, periodDays))
                .isInstanceOf(InvalidFieldException.class);
        assertThatThrownBy(() -> service.nutritionComparison(PATIENT, PATIENT, periodDays))
                .isInstanceOf(InvalidFieldException.class);
        verifyNoInteractions(aiClient, mealRepository);
    }

    @Test
    void withoutTheMealsPermissionTheNutritionOfThePatientIsNotFound() {
        allow(CAREGIVER, "glucose", "reports");

        assertThatThrownBy(() -> service.nutritionAnalysis(CAREGIVER, PATIENT, null, null, 7))
                .isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> service.weeklyNutritionSummary(CAREGIVER, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> service.nutritionComparison(CAREGIVER, PATIENT, 7))
                .isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> service.mealResponse(CAREGIVER, PATIENT, 10))
                .isInstanceOf(ResourceNotFoundException.class);
        verifyNoInteractions(aiClient, mealRepository);
    }

    @Test
    void noMealInThePeriodIsA400AndTheAiServiceIsNotCalled() {
        allow(PATIENT, "meals");
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any())).thenReturn(page());

        assertThatThrownBy(() -> service.nutritionAnalysis(PATIENT, PATIENT, null, null, 7))
                .isInstanceOf(InvalidFieldException.class);
        assertThatThrownBy(() -> service.weeklyNutritionSummary(PATIENT, PATIENT))
                .isInstanceOf(InvalidFieldException.class);
        assertThatThrownBy(() -> service.nutritionPatterns(PATIENT, PATIENT, 3))
                .isInstanceOf(InvalidFieldException.class);
        verifyNoInteractions(aiClient);
    }

    @Test
    void comparisonAnalysesTheLastPeriodAndThePeriodBeforeIt() {
        allow(CAREGIVER, "meals");
        Instant weekStart = Instant.parse("2026-09-29T00:00:00Z");
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any())).thenAnswer(call -> {
            Instant from = call.getArgument(1);
            return from.equals(weekStart) ? page(meal(10, "60", "700", null, null))
                    : page(meal(5, "40", "500", null, null));
        });
        Map<String, Object> current = Map.of("periodDays", 7, "mealCount", 1);
        Map<String, Object> previous = Map.of("periodDays", 7, "mealCount", 2);
        when(aiClient.nutritionAnalysis(any())).thenAnswer(call -> {
            FastApiNutritionAnalysisRequest request = call.getArgument(0);
            return request.mealLogs().get(0).id() == 10 ? current : previous;
        });
        when(aiClient.nutritionComparison(previous, current)).thenReturn(Map.of("status", "SUCCESS"));

        assertThat(service.nutritionComparison(CAREGIVER, PATIENT, 7)).containsEntry("status", "SUCCESS");

        verify(mealRepository).findInRange(eq(PATIENT), eq(weekStart),
                eq(Instant.parse("2026-10-06T00:00:00Z")), any());
        verify(mealRepository).findInRange(eq(PATIENT), eq(Instant.parse("2026-09-22T00:00:00Z")),
                eq(weekStart), any());
    }

    @Test
    void comparisonWithoutAMealInThePeriodBeforeIsA400() {
        allow(PATIENT, "meals");
        Instant weekStart = Instant.parse("2026-09-29T00:00:00Z");
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any())).thenAnswer(call -> {
            Instant from = call.getArgument(1);
            return from.equals(weekStart) ? page(meal(10, "60", null, null, null)) : page();
        });

        assertThatThrownBy(() -> service.nutritionComparison(PATIENT, PATIENT, 7))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessageContaining("to compare with");
        verifyNoInteractions(aiClient);
    }

    @Test
    void weeklySummaryAndPatternsSendTheirPeriod() {
        allow(PATIENT, "meals");
        when(mealRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(meal(10, "45", null, null, null)));
        when(aiClient.weeklyNutritionSummary(any())).thenReturn(Map.of("purpose", "weekly_nutrition_summary"));
        when(aiClient.nutritionPatterns(any())).thenReturn(Map.of("purpose", "nutrition_pattern_detection"));

        assertThat(service.weeklyNutritionSummary(PATIENT, PATIENT)).containsKey("purpose");
        assertThat(service.nutritionPatterns(PATIENT, PATIENT, 3)).containsKey("purpose");

        ArgumentCaptor<FastApiNutritionAnalysisRequest> weekly =
                ArgumentCaptor.forClass(FastApiNutritionAnalysisRequest.class);
        verify(aiClient).weeklyNutritionSummary(weekly.capture());
        assertThat(weekly.getValue().periodDays()).isEqualTo(7);
        ArgumentCaptor<FastApiNutritionAnalysisRequest> patterns =
                ArgumentCaptor.forClass(FastApiNutritionAnalysisRequest.class);
        verify(aiClient).nutritionPatterns(patterns.capture());
        assertThat(patterns.getValue().periodDays()).isEqualTo(3);
    }

    @Test
    void mealResponseSendsTheMealAndTheGlucoseReadingsAroundIt() {
        allow(PATIENT, "meals", "glucose");
        MealLog meal = meal(10, "60", "640", null, null);
        when(mealRepository.findByIdAndPatientId(10, PATIENT)).thenReturn(java.util.Optional.of(meal));
        when(glucoseRepository.findInRange(eq(PATIENT), any(), any(), any()))
                .thenReturn(page(glucose(4, 110), glucose(1, 165)));
        when(aiClient.mealResponse(any())).thenReturn(Map.of("status", "SUCCESS"));

        assertThat(service.mealResponse(PATIENT, PATIENT, 10)).containsEntry("status", "SUCCESS");

        Instant eatenAt = meal.getEatenAt();
        verify(glucoseRepository).findInRange(eq(PATIENT), eq(eatenAt.minus(Duration.ofMinutes(60))),
                eq(eatenAt.plus(Duration.ofMinutes(150)).plusSeconds(1)), any());
        ArgumentCaptor<FastApiMealResponseRequest> sent = ArgumentCaptor.forClass(FastApiMealResponseRequest.class);
        verify(aiClient).mealResponse(sent.capture());
        assertThat(sent.getValue().meal().id()).isEqualTo(10);
        assertThat(sent.getValue().meal().caloriesKcal()).isEqualByComparingTo("640");
        assertThat(sent.getValue().glucoseLogs()).extracting(FastApiPatientSummaryRequest.Glucose::glucoseValue)
                .containsExactly(110, 165);
    }

    @Test
    void mealResponseOfAMealThePatientDoesNotHaveIsNotFound() {
        allow(PATIENT, "meals", "glucose");
        when(mealRepository.findByIdAndPatientId(99, PATIENT)).thenReturn(java.util.Optional.empty());

        assertThatThrownBy(() -> service.mealResponse(PATIENT, PATIENT, 99))
                .isInstanceOf(ResourceNotFoundException.class);
        verifyNoInteractions(aiClient);
    }

    @Test
    void mealResponseNeedsTheGlucosePermissionToo() {
        allow(CAREGIVER, "meals");

        assertThatThrownBy(() -> service.mealResponse(CAREGIVER, PATIENT, 10))
                .isInstanceOf(ResourceNotFoundException.class);
        verifyNoInteractions(aiClient, mealRepository);
    }

    private static MealLog meal(long id, String carbs, String kcal, String protein, String fat) {
        MealLog log = new MealLog(PATIENT, null, MealSource.MANUAL);
        log.update(MealType.LUNCH, NOW.minus(Duration.ofHours(3)), "lahmacun", decimal(carbs), decimal(kcal),
                decimal(protein), decimal(fat), null);
        return withId(log, id);
    }

    private static BigDecimal decimal(String value) {
        return value == null ? null : new BigDecimal(value);
    }

    private void allow(long viewer, String... permissions) {
        when(patientAccessRepository.canAccess(anyLong(), anyLong(), any())).thenAnswer(call -> (long) call
                .getArgument(0) == viewer && (long) call.getArgument(1) == PATIENT
                && List.of(permissions).contains(call.getArgument(2)));
    }

    @SafeVarargs
    private static <T> PageImpl<T> page(T... logs) {
        return new PageImpl<>(List.of(logs), PageRequest.of(0, AiService.MAX_SUMMARY_RECORDS), logs.length);
    }

    private static GlucoseLog glucose(long id, int value) {
        GlucoseLog log = new GlucoseLog(PATIENT, null, GlucoseSource.MANUAL, PATIENT);
        log.update(value, NOW.minus(Duration.ofHours(id)), null, null);
        return withId(log, id);
    }

    private static MealLog meal(long id, BigDecimal carbs) {
        MealLog log = new MealLog(PATIENT, null, MealSource.MANUAL);
        log.update(MealType.BREAKFAST, NOW.minus(Duration.ofHours(3)), "oatmeal", carbs, null, null, null, null);
        return withId(log, id);
    }

    private static ActivityLog activity(long id, BigDecimal minutes) {
        ActivityLog log = new ActivityLog(PATIENT, null, ActivitySource.MANUAL);
        log.update("walking", NOW.minus(Duration.ofHours(2)), minutes, null, null, null, ActivityIntensity.LOW, null);
        return withId(log, id);
    }

    private static <T> T withId(T log, long id) {
        ReflectionTestUtils.setField(log, "id", id);
        return log;
    }
}
