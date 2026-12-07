package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;

import com.diamate.backend.api.dto.request.FoodCreateRequest;
import com.diamate.backend.api.dto.request.FoodUpdateRequest;
import com.diamate.backend.api.dto.response.AdminFoodResponse;
import com.diamate.backend.exception.ResourceConflictException;
import com.diamate.backend.repository.FoodCatalogRepository;
import com.diamate.backend.service.FoodCatalogService;

/** The admin's food catalog with the real database: add, edit, verify, search and the audit rows. */
class AdminFoodCatalogIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private FoodCatalogService foods;

    @Autowired
    private FoodCatalogRepository repository;

    @Autowired
    private NamedParameterJdbcTemplate jdbc;

    /**
     * The integration tests share one database: foods added here (all named it_...) must not stay, or
     * FoodCatalogIntegrationTest, which counts the migrated catalog, fails when it runs after this class.
     */
    @AfterEach
    void removeTheFoodsAddedHere() {
        jdbc.update("DELETE FROM food_catalog WHERE name LIKE 'it\\_%'", Map.of());
    }

    @Test
    void anAdminAddsVerifiesAndEditsAFood() {
        long admin = admin();
        String name = "it_food_" + UUID.randomUUID().toString().substring(0, 8);

        AdminFoodResponse created = foods.create(admin, new FoodCreateRequest(name, "Test dish",
                new BigDecimal("150.0"), new BigDecimal("20.0"), new BigDecimal("6.5"), new BigDecimal("4.0"),
                new BigDecimal("200"), null));
        assertThat(created.verified()).isFalse();
        assertThat(created.nutritionSource()).isEqualTo("admin");
        assertThat(created.createdAt()).isNotNull();

        assertThat(foods.setVerified(admin, created.id(), true).verified()).isTrue();
        // The photo-recognition lookup reads the same row: the new food is there, verified.
        assertThat(repository.findByNameIn(List.of(name))).singleElement()
                .satisfies(item -> assertThat(item.isVerified()).isTrue());

        AdminFoodResponse edited = foods.update(admin, created.id(), new FoodUpdateRequest("Test dish",
                new BigDecimal("160.0"), new BigDecimal("20.0"), new BigDecimal("6.5"), new BigDecimal("5.0"),
                new BigDecimal("200"), "USDA"));
        assertThat(edited.verified()).isFalse(); // a new value needs a new check

        Map<String, Object> row = jdbc.queryForMap("""
                SELECT kcal_per_100g, protein_g_per_100g, fat_g_per_100g, nutrition_source, is_verified FROM food_catalog WHERE id = :id""",
                Map.of("id", created.id()));
        assertThat((BigDecimal) row.get("kcal_per_100g")).isEqualByComparingTo("160.0");
        assertThat((BigDecimal) row.get("protein_g_per_100g")).isEqualByComparingTo("6.5");
        assertThat((BigDecimal) row.get("fat_g_per_100g")).isEqualByComparingTo("5.0");
        assertThat(row.get("nutrition_source")).isEqualTo("USDA");
        assertThat(row.get("is_verified")).isEqualTo(false);

        List<String> actions = jdbc.queryForList("""
                SELECT action FROM audit_logs WHERE entity_type = 'FOOD' AND entity_id = :id AND user_id = :admin
                ORDER BY id""", Map.of("id", String.valueOf(created.id()), "admin", admin), String.class);
        assertThat(actions).containsExactly("FOOD_CREATED", "FOOD_VERIFIED", "FOOD_UPDATED");
    }

    @Test
    void aSeededNameIsTaken() {
        // pizza is a Food-101 class, in the catalog since V10.
        assertThatThrownBy(() -> foods.create(admin(), new FoodCreateRequest("pizza", "Pizza", null, null, null, null, null, null)))
                .isInstanceOf(ResourceConflictException.class);
    }

    @Test
    void searchFindsByMachineOrDisplayNameAndFiltersVerified() {
        long admin = admin();
        String tag = "it_zq" + UUID.randomUUID().toString().substring(0, 6);
        String word = "zz" + UUID.randomUUID().toString().substring(0, 6); // only in the soup's display name
        AdminFoodResponse soup = foods.create(admin, new FoodCreateRequest(tag + "_soup", "Lentil soup " + word,
                new BigDecimal("60.0"), new BigDecimal("9.0"), null, null, null, null));
        AdminFoodResponse pie = foods.create(admin, new FoodCreateRequest(tag + "_pie", "Spinach pie",
                new BigDecimal("250.0"), new BigDecimal("25.0"), null, null, null, null));
        foods.setVerified(admin, pie.id(), true);

        assertThat(foods.search(tag.toUpperCase(), null, 0, 50).items()).extracting(AdminFoodResponse::id)
                .containsExactlyInAnyOrder(soup.id(), pie.id());
        assertThat(foods.search(word, null, 0, 50).items()).extracting(AdminFoodResponse::id)
                .containsExactly(soup.id());
        assertThat(foods.search(tag, true, 0, 50).items()).extracting(AdminFoodResponse::id)
                .containsExactly(pie.id());
        // "_" is a plain character: "it_zq..." must not match "itXzq...".
        assertThat(foods.search(tag.replace("it_", "it%"), null, 0, 50).items()).isEmpty();
    }
}
