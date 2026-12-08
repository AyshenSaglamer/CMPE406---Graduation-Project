package com.diamate.backend.service;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.FoodCreateRequest;
import com.diamate.backend.api.dto.request.FoodUpdateRequest;
import com.diamate.backend.api.dto.response.AdminFoodResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.FoodCatalogItem;
import com.diamate.backend.exception.ResourceConflictException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.FoodCatalogRepository;
import com.diamate.backend.service.AuditService.FoodChange;

/**
 * The admin's food catalog (/admin/foods, ADMIN only, enforced in AdminFoodController): list, add, edit and mark the
 * values verified. The photo recognition reads the same rows (FoodRecognitionService), so a verified food is shown
 * without the "approximate" label. Every change is audited with the admin as actor and the food as entity.
 */
@Service
public class FoodCatalogService {

    /** Source written when the admin does not name one. */
    static final String DEFAULT_SOURCE = "admin";

    private final FoodCatalogRepository repository;
    private final AuditService auditService;

    public FoodCatalogService(FoodCatalogRepository repository, AuditService auditService) {
        this.repository = repository;
        this.auditService = auditService;
    }

    /** Both filters optional. q is looked for in the machine name and the display name. Alphabetical. */
    @Transactional(readOnly = true)
    public PageResponse<AdminFoodResponse> search(String q, Boolean verified, int page, int size) {
        Pageable pageable = LogRules.page(page, size);
        String pattern = SearchText.likePattern(q);
        return PageResponse.from(repository.searchForAdmin(verified, pattern, pageable), AdminFoodResponse::from);
    }

    /** 409 if the machine name is taken (also when two admins add it at the same moment). Starts unverified. */
    @Transactional
    public AdminFoodResponse create(long adminId, FoodCreateRequest request) {
        String name = request.name().trim();
        if (repository.existsByName(name)) {
            throw nameTaken(name);
        }
        FoodCatalogItem saved;
        try {
            saved = repository.saveAndFlush(FoodCatalogItem.added(name, request.displayName().trim(),
                    request.kcalPer100g(), request.carbsGPer100g(), request.proteinGPer100g(), request.fatGPer100g(),
                    request.defaultServingG(), source(request.nutritionSource())));
        } catch (DataIntegrityViolationException e) {
            if (DatabaseErrors.isUniqueViolation(e)) {
                throw nameTaken(name);
            }
            throw e;
        }
        auditService.foodChanged(adminId, saved.getId(), FoodChange.FOOD_CREATED);
        return AdminFoodResponse.from(saved);
    }

    /** Every editable field; a change of calories, carbs, protein, fat or serving clears verified. Only a real change is audited. */
    @Transactional
    public AdminFoodResponse update(long adminId, long foodId, FoodUpdateRequest request) {
        FoodCatalogItem food = find(foodId);
        boolean changed = food.edit(request.displayName().trim(), request.kcalPer100g(), request.carbsGPer100g(),
                request.proteinGPer100g(), request.fatGPer100g(), request.defaultServingG(), source(request.nutritionSource()));
        if (changed) {
            auditService.foodChanged(adminId, foodId, FoodChange.FOOD_UPDATED);
        }
        return AdminFoodResponse.from(food);
    }

    /**
     * Marks the values checked (true) or not (false). A food without calories or carbs cannot be verified (409).
     * Asking for the state it already has changes nothing.
     */
    @Transactional
    public AdminFoodResponse setVerified(long adminId, long foodId, boolean verified) {
        FoodCatalogItem food = find(foodId);
        if (food.isVerified() == verified) {
            return AdminFoodResponse.from(food);
        }
        if (verified && !food.hasNutritionValues()) {
            throw new ResourceConflictException("A food needs calories and carbs before it can be verified");
        }
        food.changeVerified(verified);
        auditService.foodChanged(adminId, foodId, verified ? FoodChange.FOOD_VERIFIED : FoodChange.FOOD_UNVERIFIED);
        return AdminFoodResponse.from(food);
    }

    private FoodCatalogItem find(long foodId) {
        return repository.findById(foodId).orElseThrow(() -> new ResourceNotFoundException("Food not found"));
    }

    private static String source(String nutritionSource) {
        return nutritionSource == null || nutritionSource.isBlank() ? DEFAULT_SOURCE : nutritionSource.trim();
    }

    private static ResourceConflictException nameTaken(String name) {
        return new ResourceConflictException("A food named " + name + " already exists");
    }
}
