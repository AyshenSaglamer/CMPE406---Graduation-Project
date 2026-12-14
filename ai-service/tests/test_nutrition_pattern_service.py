import pytest

from services.nutrition_pattern_service import (
    detect_nutrition_patterns,
)


def _nutrition_summary(incomplete=False):
    return {
        "status": "SUCCESS",
        "periodDays": 7,
        "dailyNutrition": [
            {
                "date": "2026-11-27",
                "mealCount": 2,
                "caloriesKcal": 1500,
                "carbsG": 150,
                "proteinG": 70,
                "fatG": 50,
            },
            {
                "date": "2026-11-28",
                "mealCount": 2,
                "caloriesKcal": 1550,
                "carbsG": 155,
                "proteinG": 72,
                "fatG": 52,
            },
            {
                "date": "2026-11-29",
                "mealCount": 0,
                "caloriesKcal": 0,
                "carbsG": 0,
                "proteinG": 0,
                "fatG": 0,
            },
            {
                "date": "2026-11-30",
                "mealCount": 2,
                "caloriesKcal": 1700,
                "carbsG": 190,
                "proteinG": 80,
                "fatG": 60,
            },
            {
                "date": "2026-12-01",
                "mealCount": 2,
                "caloriesKcal": 1520,
                "carbsG": 148,
                "proteinG": 71,
                "fatG": 51,
            },
            {
                "date": "2026-12-02",
                "mealCount": 0,
                "caloriesKcal": 0,
                "carbsG": 0,
                "proteinG": 0,
                "fatG": 0,
            },
            {
                "date": "2026-12-03",
                "mealCount": 2,
                "caloriesKcal": 1800,
                "carbsG": 210,
                "proteinG": 85,
                "fatG": 65,
            },
        ],
        "dataQuality": {
            "hasIncompleteNutrition": incomplete,
        },
    }


def test_detect_nutrition_patterns():
    result = detect_nutrition_patterns(
        _nutrition_summary()
    )

    assert result["status"] == "SUCCESS"
    assert result["periodDays"] == 7
    assert result["daysWithLoggedMeals"] == 5

    assert result["daysWithoutLoggedMeals"] == [
        "2026-11-29",
        "2026-12-02",
    ]

    assert (
        result["repeatedCarbohydratePattern"][
            "detected"
        ]
        is True
    )

    assert len(
        result["repeatedCarbohydratePattern"][
            "matchingDays"
        ]
    ) > 0


def test_variability_is_calculated():
    result = detect_nutrition_patterns(
        _nutrition_summary()
    )

    carbs = result[
        "nutrientVariability"
    ]["carbsG"]

    assert carbs["average"] > 0
    assert carbs["range"] == 62.0

    assert (
        carbs["relativeRangePercent"]
        is not None
    )


def test_incomplete_data_is_reported():
    result = detect_nutrition_patterns(
        _nutrition_summary(
            incomplete=True
        )
    )

    assert (
        result["dataQuality"][
            "hasIncompleteNutrition"
        ]
        is True
    )

    assert any(
        "incomplete" in observation.lower()
        for observation in result[
            "observations"
        ]
    )


def test_invalid_period_is_rejected():
    summary = _nutrition_summary()
    summary["periodDays"] = 5

    with pytest.raises(
        ValueError,
        match="3-day or 7-day",
    ):
        detect_nutrition_patterns(
            summary
        )


def test_missing_daily_nutrition_is_rejected():
    summary = _nutrition_summary()
    summary["dailyNutrition"] = []

    with pytest.raises(
        ValueError,
        match="Daily nutrition data is required",
    ):
        detect_nutrition_patterns(
            summary
        )
