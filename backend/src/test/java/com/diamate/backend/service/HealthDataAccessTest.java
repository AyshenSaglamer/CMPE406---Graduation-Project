package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

import java.util.Arrays;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;

/**
 * The one place that decides whether a viewer may read or write a patient's data. The rule itself lives in the
 * database function fn_can_access; it is tested on a real database by Database/tools/access_rules_test.sql and
 * through the API by the Postman folder "Permissions (Week 3)".
 */
@ExtendWith(MockitoExtension.class)
class HealthDataAccessTest {

    private static final long PATIENT = 5;
    private static final long OTHER_PATIENT = 6;
    private static final long CLINICIAN = 2;

    /** Permission names fn_can_access understands (Database/sql/07_app_functions_views.sql); anything else is false. */
    private static final Set<String> DATABASE_PERMISSIONS =
            Set.of("glucose", "meals", "medications", "activity", "reports", "alerts", "recommend", "write");

    @Mock
    private PatientAccessRepository repository;

    @Mock
    private AuditService auditService;

    private HealthDataAccess access;

    @BeforeEach
    void setUp() {
        access = new HealthDataAccess(repository, auditService);
    }

    @Test
    void eachDataTypeIsSharedByTheExpectedPermission() {
        // Pinned on purpose: changing a mapping changes who can see what, so it must be a deliberate change.
        Map<PatientDataType, String> expected = Map.ofEntries(
                Map.entry(PatientDataType.OVERVIEW, "glucose"),
                Map.entry(PatientDataType.GLUCOSE_LOGS, "glucose"),
                Map.entry(PatientDataType.INSULIN_LOGS, "medications"),
                Map.entry(PatientDataType.MEAL_LOGS, "meals"),
                Map.entry(PatientDataType.ACTIVITY_LOGS, "activity"),
                Map.entry(PatientDataType.ALERTS, "alerts"),
                Map.entry(PatientDataType.REPORTS, "reports"),
                Map.entry(PatientDataType.REMINDERS, "medications"),
                Map.entry(PatientDataType.CLINICAL, "reports"),
                // One audit entity type per clinical resource (their ids come from different sequences).
                Map.entry(PatientDataType.LAB_RESULTS, "reports"),
                Map.entry(PatientDataType.LAB_DOCUMENTS, "reports"),
                Map.entry(PatientDataType.VITAL_SIGNS, "reports"),
                Map.entry(PatientDataType.SCREENINGS, "reports"),
                Map.entry(PatientDataType.CLINICAL_EVENTS, "reports"),
                Map.entry(PatientDataType.CONDITIONS, "reports"),
                Map.entry(PatientDataType.CLINICAL_NOTES, "reports"),
                Map.entry(PatientDataType.TREATMENT_PLANS, "reports"),
                Map.entry(PatientDataType.RECOMMENDATIONS, "recommend"));

        Map<PatientDataType, String> actual = Arrays.stream(PatientDataType.values())
                .collect(Collectors.toMap(type -> type, PatientDataType::permission));

        assertThat(actual).isEqualTo(expected);
    }

    @ParameterizedTest
    @EnumSource(PatientDataType.class)
    void everyPermissionIsOneTheDatabaseUnderstands(PatientDataType type) {
        // A typo here would not fail loudly: fn_can_access answers false for an unknown name, so the care team
        // would silently lose access.
        assertThat(DATABASE_PERMISSIONS).contains(type.permission());
    }

    @ParameterizedTest
    @EnumSource(PatientDataType.class)
    void theDatabaseIsAskedWithThePermissionOfTheDataType(PatientDataType type) {
        when(repository.canAccess(CLINICIAN, PATIENT, type.permission())).thenReturn(true);

        assertThatCode(() -> access.checkCanRead(CLINICIAN, PATIENT, type)).doesNotThrowAnyException();

        verify(repository).canAccess(CLINICIAN, PATIENT, type.permission());
    }

    @ParameterizedTest
    @EnumSource(PatientDataType.class)
    void refusedReadIs404AndAudited(PatientDataType type) {
        when(repository.canAccess(CLINICIAN, PATIENT, type.permission())).thenReturn(false);

        assertThatThrownBy(() -> access.checkCanRead(CLINICIAN, PATIENT, type))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found"); // same answer as an unknown patient id

        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, type, false);
    }

    @Test
    void allowedReadByTheCareTeamIsAudited() {
        when(repository.canAccess(CLINICIAN, PATIENT, "glucose")).thenReturn(true);

        access.checkCanRead(CLINICIAN, PATIENT, PatientDataType.GLUCOSE_LOGS);

        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.GLUCOSE_LOGS, true);
    }

    @Test
    void thePatientReadingTheirOwnDataIsNotAudited() {
        when(repository.canAccess(PATIENT, PATIENT, "meals")).thenReturn(true);

        access.checkCanRead(PATIENT, PATIENT, PatientDataType.MEAL_LOGS);

        verifyNoInteractions(auditService);
    }

    @Test
    void canReadAnswersWithoutThrowingAndStillAudits() {
        when(repository.canAccess(CLINICIAN, PATIENT, "activity")).thenReturn(false);

        assertThat(access.canRead(CLINICIAN, PATIENT, PatientDataType.ACTIVITY_LOGS)).isFalse();

        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.ACTIVITY_LOGS, false);
    }

    @Test
    void includeIfAllowedAuditsOnlyAnIncludedPart() {
        when(repository.canAccess(CLINICIAN, PATIENT, "meals")).thenReturn(true);
        when(repository.canAccess(CLINICIAN, PATIENT, "activity")).thenReturn(false);

        assertThat(access.includeIfAllowed(CLINICIAN, PATIENT, PatientDataType.MEAL_LOGS)).isTrue();
        assertThat(access.includeIfAllowed(CLINICIAN, PATIENT, PatientDataType.ACTIVITY_LOGS)).isFalse();

        verify(auditService).patientDataViewed(CLINICIAN, PATIENT, PatientDataType.MEAL_LOGS, true);
        verifyNoMoreInteractions(auditService); // the left-out activities are not a refused read
    }

    @Test
    void includeIfAllowedDoesNotAuditThePatientsOwnData() {
        when(repository.canAccess(PATIENT, PATIENT, "meals")).thenReturn(true);

        assertThat(access.includeIfAllowed(PATIENT, PATIENT, PatientDataType.MEAL_LOGS)).isTrue();

        verifyNoInteractions(auditService);
    }

    @Test
    void thePatientMayWriteTheirOwnData() {
        assertThatCode(() -> access.checkCanWrite(PATIENT, PATIENT)).doesNotThrowAnyException();
        verifyNoInteractions(repository, auditService);
    }

    @Test
    void nobodyElseMayWriteWithoutTheWritePermission() {
        // Only fn_can_access 'write' (a managing caregiver) counts; view permissions never allow writing.
        when(repository.canAccess(CLINICIAN, PATIENT, "write")).thenReturn(false);
        when(repository.canAccess(OTHER_PATIENT, PATIENT, "write")).thenReturn(false);

        assertThatThrownBy(() -> access.checkCanWrite(CLINICIAN, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found");
        assertThatThrownBy(() -> access.checkCanWrite(OTHER_PATIENT, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class);

        verify(repository, never()).canAccess(anyLong(), anyLong(), org.mockito.ArgumentMatchers.eq("glucose"));
        verify(auditService, never()).patientDataViewed(anyLong(), anyLong(), any(), anyBoolean());
    }

    @Test
    void theManagingCaregiverMayWriteTheirDependentsData() {
        long caregiver = 9;
        when(repository.canAccess(caregiver, PATIENT, "write")).thenReturn(true);

        assertThatCode(() -> access.checkCanWrite(caregiver, PATIENT)).doesNotThrowAnyException();
        verifyNoInteractions(auditService);
    }

    @Test
    void aClinicianOrCaregiverCannotWriteClinicalDataToTheirOwnId() {
        // viewer == patient, but the account has no patient profile: the insert would fail on the foreign key (500).
        when(repository.hasPatientProfile(CLINICIAN)).thenReturn(false);

        assertThatThrownBy(() -> access.checkCanWriteClinical(CLINICIAN, CLINICIAN))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found");
    }

    @Test
    void clinicalWriteUsesClinicalWritePermission() {
        when(repository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.canAccess(OTHER_PATIENT, PATIENT, "clinical_write")).thenReturn(false);
        when(repository.hasPatientProfile(PATIENT)).thenReturn(true);

        assertThatCode(() -> access.checkCanWriteClinical(PATIENT, PATIENT)).doesNotThrowAnyException();
        assertThatCode(() -> access.checkCanWriteClinical(CLINICIAN, PATIENT)).doesNotThrowAnyException();
        assertThatThrownBy(() -> access.checkCanWriteClinical(OTHER_PATIENT, PATIENT))
                .isInstanceOf(ResourceNotFoundException.class)
                .hasMessage("Patient not found");
        verify(repository, never()).canAccess(anyLong(), anyLong(), org.mockito.ArgumentMatchers.eq("write"));
    }

    @Test
    void authorMayUpdateOwnRecord() {
        assertThatCode(() -> access.checkCanChange(CLINICIAN, PATIENT, CLINICIAN, false)).doesNotThrowAnyException();
        assertThatCode(() -> access.checkCanChange(PATIENT, PATIENT, PATIENT, false)).doesNotThrowAnyException();
    }

    @Test
    void otherUserGets403OnUpdate() {
        assertThatThrownBy(() -> access.checkCanChange(PATIENT, PATIENT, CLINICIAN, false))
                .isInstanceOf(NotRecordOwnerException.class)
                .hasMessage("Only the person who entered this record can change it");
        assertThatThrownBy(() -> access.checkCanChange(CLINICIAN, PATIENT, PATIENT, true))
                .isInstanceOf(NotRecordOwnerException.class);
    }

    @Test
    void nullAuthorOnlyPatientMayChange() {
        assertThatCode(() -> access.checkCanChange(PATIENT, PATIENT, null, false)).doesNotThrowAnyException();
        assertThatCode(() -> access.checkCanChange(PATIENT, PATIENT, null, true)).doesNotThrowAnyException();
        assertThatThrownBy(() -> access.checkCanChange(CLINICIAN, PATIENT, null, false))
                .isInstanceOf(NotRecordOwnerException.class);
        assertThatThrownBy(() -> access.checkCanChange(CLINICIAN, PATIENT, null, true))
                .isInstanceOf(NotRecordOwnerException.class);
    }

    @Test
    void patientMayDeleteButNotUpdateOrphanedRecord() {
        // The author lost clinical write access (relationship ended): the patient may remove the record, not edit it.
        when(repository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(false);

        assertThatCode(() -> access.checkCanChange(PATIENT, PATIENT, CLINICIAN, true)).doesNotThrowAnyException();
        assertThatThrownBy(() -> access.checkCanChange(PATIENT, PATIENT, CLINICIAN, false))
                .isInstanceOf(NotRecordOwnerException.class);
    }

    @Test
    void patientMayNotDeleteWhileAuthorStillHasAccess() {
        when(repository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> access.checkCanChange(PATIENT, PATIENT, CLINICIAN, true))
                .isInstanceOf(NotRecordOwnerException.class);
    }

    @Test
    void createByPatientIsNotAudited() {
        access.recordCreate(PATIENT, PATIENT, PatientDataType.CLINICAL, 7);

        verifyNoInteractions(auditService);
    }

    @Test
    void createByClinicianIsAudited() {
        access.recordCreate(CLINICIAN, PATIENT, PatientDataType.CLINICAL, 7);

        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CLINICAL, 7,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }
}
