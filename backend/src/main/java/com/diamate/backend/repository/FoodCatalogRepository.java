package com.diamate.backend.repository;

import java.util.Collection;
import java.util.List;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import com.diamate.backend.entity.FoodCatalogItem;

public interface FoodCatalogRepository extends JpaRepository<FoodCatalogItem, Long> {

    List<FoodCatalogItem> findByNameIn(Collection<String> names);

    boolean existsByName(String name);

    long countByVerifiedTrue();

    /**
     * The admin's catalog list. Both filters optional (null = none). pattern is a LIKE pattern with % and _ escaped
     * by \ (FoodCatalogService), compared lower case with the machine name and the display name. Alphabetical.
     * cast(... as String): a null parameter still has a type for PostgreSQL inside lower(...).
     */
    @Query("""
            select f from FoodCatalogItem f
            where (:verified is null or f.verified = :verified)
              and (cast(:pattern as String) is null
                   or lower(f.name) like lower(cast(:pattern as String)) escape '\\'
                   or lower(f.displayName) like lower(cast(:pattern as String)) escape '\\')
            order by lower(f.displayName), f.id""")
    Page<FoodCatalogItem> searchForAdmin(@Param("verified") Boolean verified, @Param("pattern") String pattern,
            Pageable pageable);

    /**
     * Foods whose display name ("Çiğ köfte") or class name ("cig_kofte") contains the text; names that start with it
     * come first. displayText is lower case; nameText is lower case with spaces as underscores ("cig kofte" ->
     * "cig_kofte"). Neither may contain the LIKE wildcards % and _ typed by the user (the service removes them).
     */
    @Query("""
            select f from FoodCatalogItem f
            where lower(f.displayName) like concat('%', :displayText, '%') or f.name like concat('%', :nameText, '%')
            order by case when lower(f.displayName) like concat(:displayText, '%')
                               or f.name like concat(:nameText, '%') then 0 else 1 end,
                     f.displayName
            """)
    List<FoodCatalogItem> search(@Param("displayText") String displayText, @Param("nameText") String nameText,
            Pageable page);
}
