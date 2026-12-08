package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.sql.SQLException;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.FoodCreateRequest;
import com.diamate.backend.api.dto.request.FoodUpdateRequest;
import com.diamate.backend.api.dto.response.AdminFoodResponse;
import com.diamate.backend.entity.FoodCatalogItem;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceConflictException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.FoodCatalogRepository;
import com.diamate.backend.service.AuditService.FoodChange;

/** The admin's food catalog: list, add, edit and "verified". Repository and audit are mocks. */
@ExtendWith(MockitoExtension.class)
class FoodCatalogServiceTest {

    private static final long ADMIN = 1L;

    @Mock
    private FoodCatalogRepository repository;

    @Mock
    private AuditService auditService;

    private FoodCatalogService service;

    @BeforeEach
    void setUp() {
        service = new FoodCatalogService(repository, auditService);
    }

    // ---------- list ----------

    @Test
    void searchTextIsEscapedAndTheVerifiedFilterPassedOn() {
        when(repository.searchForAdmin(any(), any(), any())).thenReturn(Page.empty());

        service.search("  ice_cream%  ", false, 1, 20);

        verify(repository).searchForAdmin(false, "%ice\\_cream\\%%", PageRequest.of(1, 20));
    }

    @Test
    void blankSearchTextMeansNoTextFilterAndBadPagingIs400() {
        when(repository.searchForAdmin(any(), any(), any())).thenReturn(Page.empty());

        service.search(" ", null, 0, 50);

        verify(repository).searchForAdmin(null, null, PageRequest.of(0, 50));
        assertThatThrownBy(() -> service.search(null, null, 0, 500)).isInstanceOf(InvalidFieldException.class);
    }

    // ---------- create ----------

    @Test
    void aNewFoodStartsUnverifiedAndIsAudited() {
        when(repository.existsByName("menemen")).thenReturn(false);
        when(repository.saveAndFlush(any(FoodCatalogItem.class))).thenAnswer(i -> withId(i.getArgument(0), 300L));

        AdminFoodResponse created = service.create(ADMIN, new FoodCreateRequest(" menemen ", " Menemen ",
                new BigDecimal("110.0"), new BigDecimal("4.5"), new BigDecimal("6.0"), new BigDecimal("8.0"),
                new BigDecimal("250"), null));

        ArgumentCaptor<FoodCatalogItem> saved = ArgumentCaptor.forClass(FoodCatalogItem.class);
        verify(repository).saveAndFlush(saved.capture());
        assertThat(saved.getValue().getName()).isEqualTo("menemen"); // trimmed
        assertThat(saved.getValue().getDisplayName()).isEqualTo("Menemen");
        assertThat(saved.getValue().getProteinGPer100g()).isEqualByComparingTo("6.0");
        assertThat(saved.getValue().getFatGPer100g()).isEqualByComparingTo("8.0");
        assertThat(saved.getValue().isVerified()).isFalse();
        assertThat(saved.getValue().getNutritionSource()).isEqualTo("admin"); // when not given
        assertThat(created.id()).isEqualTo(300L);
        verify(auditService).foodChanged(ADMIN, 300L, FoodChange.FOOD_CREATED);
    }

    @Test
    void aTakenNameIs409() {
        when(repository.existsByName("pizza")).thenReturn(true);

        assertThatThrownBy(() -> service.create(ADMIN, new FoodCreateRequest("pizza", "Pizza", null, null, null, null, null, null)))
                .isInstanceOf(ResourceConflictException.class);
        verify(repository, never()).saveAndFlush(any());
        verifyNoInteractions(auditService);
    }

    @Test
    void aNameTakenAtTheSameMomentIsAlso409() {
        when(repository.existsByName("pizza")).thenReturn(false);
        when(repository.saveAndFlush(any())).thenThrow(new DataIntegrityViolationException("duplicate",
                new SQLException("duplicate key value violates unique constraint", "23505")));

        assertThatThrownBy(() -> service.create(ADMIN, new FoodCreateRequest("pizza", "Pizza", null, null, null, null, null, null)))
                .isInstanceOf(ResourceConflictException.class);
    }

    // ---------- update ----------

    @Test
    void changingANutritionValueClearsVerified() {
        FoodCatalogItem pizza = food(76L, true);
        when(repository.findById(76L)).thenReturn(Optional.of(pizza));

        AdminFoodResponse updated = service.update(ADMIN, 76L, new FoodUpdateRequest("Pizza (slice)",
                new BigDecimal("270.0"), new BigDecimal("33.0"), new BigDecimal("11.4"), new BigDecimal("10.4"),
                new BigDecimal("107.0"), "USDA"));

        // Verified values are the ones an admin checked; new values need a new check.
        assertThat(updated.verified()).isFalse();
        assertThat(updated.kcalPer100g()).isEqualByComparingTo("270.0");
        assertThat(updated.displayName()).isEqualTo("Pizza (slice)");
        assertThat(updated.nutritionSource()).isEqualTo("USDA");
        verify(auditService).foodChanged(ADMIN, 76L, FoodChange.FOOD_UPDATED);
    }

    @Test
    void changingOnlyTheNameOrSourceKeepsVerified() {
        when(repository.findById(76L)).thenReturn(Optional.of(food(76L, true)));

        AdminFoodResponse updated = service.update(ADMIN, 76L, new FoodUpdateRequest("Pizza margherita",
                new BigDecimal("266.0"), new BigDecimal("33.0"), new BigDecimal("11.4"), new BigDecimal("10.4"),
                new BigDecimal("107.0"), "USDA FoodData Central"));

        assertThat(updated.verified()).isTrue();
    }

    @Test
    void changingProteinOrFatAlsoClearsVerified() {
        when(repository.findById(76L)).thenReturn(Optional.of(food(76L, true)));

        AdminFoodResponse updated = service.update(ADMIN, 76L, new FoodUpdateRequest("Pizza",
                new BigDecimal("266.0"), new BigDecimal("33.0"), new BigDecimal("11.4"), new BigDecimal("12.0"),
                new BigDecimal("107.0"), null));

        assertThat(updated.verified()).isFalse();
        assertThat(updated.fatGPer100g()).isEqualByComparingTo("12.0");
    }

    @Test
    void updatingAnUnknownFoodIs404() {
        when(repository.findById(9L)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.update(ADMIN, 9L, new FoodUpdateRequest("X", null, null, null, null, null, null)))
                .isInstanceOf(ResourceNotFoundException.class);
        verifyNoInteractions(auditService);
    }

    // ---------- verification ----------

    @Test
    void verifyingIsAudited() {
        when(repository.findById(76L)).thenReturn(Optional.of(food(76L, false)));

        assertThat(service.setVerified(ADMIN, 76L, true).verified()).isTrue();
        verify(auditService).foodChanged(ADMIN, 76L, FoodChange.FOOD_VERIFIED);
    }

    @Test
    void unverifyingIsAuditedAndTheSameValueChangesNothing() {
        when(repository.findById(76L)).thenReturn(Optional.of(food(76L, true)));

        assertThat(service.setVerified(ADMIN, 76L, true).verified()).isTrue();
        verifyNoInteractions(auditService); // already verified: nothing to record

        assertThat(service.setVerified(ADMIN, 76L, false).verified()).isFalse();
        verify(auditService).foodChanged(ADMIN, 76L, FoodChange.FOOD_UNVERIFIED);
    }

    @Test
    void aFoodWithoutCarbsOrCaloriesCannotBeVerified() {
        FoodCatalogItem lahmacun = new FoodCatalogItem(130L, "lahmacun", "Lahmacun", null, null, null, false);
        when(repository.findById(130L)).thenReturn(Optional.of(lahmacun));

        assertThatThrownBy(() -> service.setVerified(ADMIN, 130L, true))
                .isInstanceOf(ResourceConflictException.class)
                .hasMessageContaining("calories and carbs");
        assertThat(lahmacun.isVerified()).isFalse();
        verifyNoInteractions(auditService);
    }

    private static FoodCatalogItem food(long id, boolean verified) {
        return new FoodCatalogItem(id, "pizza", "Pizza", new BigDecimal("266.0"), new BigDecimal("33.0"),
                new BigDecimal("11.4"), new BigDecimal("10.4"), new BigDecimal("107.0"), verified);
    }

    private static FoodCatalogItem withId(FoodCatalogItem item, long id) {
        ReflectionTestUtils.setField(item, "id", id);
        return item;
    }
}
