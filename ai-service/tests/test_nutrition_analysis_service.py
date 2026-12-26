from datetime import date

import pytest

from services.nutrition_analysis_service import (
    analyze_nutrition_period,
    analyze_seven_day_nutrition,
    analyze_three_day_nutrition,
)


def test_three_day_nutrition_analysis():
    meal_logs = [
        {
            "eatenAt": "2026-12-01T08:00:00Z",
            "caloriesKcal": 400,
            "carbsG": 40,
            "proteinG": 20,
            "fatG": 15,
        },
        {
            "eatenAt": "2026-12-02T13:00:00Z",
            "caloriesKcal": 600,
            "carbsG": 70,
            "proteinG": 30,
            "fatG": 20,
        },
        {
            "eatenAt": "2026-12-03T19:00:00Z",
            "caloriesKcal": 500,
            "carbsG": 50,
            "proteinG": 25,
            "fatG": 18,
        },
    ]

    result = analyze_three_day_nutrition(
        meal_logs
    )

    assert result["status"] == "SUCCESS"
    assert result["periodDays"] == 3
    assert result["mealCount"] == 3

    assert result["periodTotals"] == {
        "caloriesKcal": 1500.0,
        "carbsG": 160.0,
        "proteinG": 75.0,
        "fatG": 53.0,
    }

    assert result["dailyAverages"] == {
        "caloriesKcal": 500.0,
        "carbsG": 53.33,
        "proteinG": 25.0,
        "fatG": 17.67,
    }

    assert (
        result["dataQuality"][
            "hasIncompleteNutrition"
        ]
        is False
    )


def test_seven_day_nutrition_analysis():
    meal_logs = [
        {
            "eatenAt": "2026-11-27T08:00:00Z",
            "caloriesKcal": 300,
            "carbsG": 30,
            "proteinG": 15,
            "fatG": 10,
        },
        {
            "eatenAt": "2026-12-03T18:00:00Z",
            "caloriesKcal": 700,
            "carbsG": 80,
            "proteinG": 40,
            "fatG": 25,
        },
    ]

    result = analyze_seven_day_nutrition(
        meal_logs
    )

    assert result["periodDays"] == 7
    assert result["mealCount"] == 2

    assert result["periodTotals"][
        "caloriesKcal"
    ] == 1000.0

    assert len(
        result["dailyNutrition"]
    ) == 7


def test_incomplete_nutrition_is_reported():
    meal_logs = [
        {
            "eatenAt": "2026-12-03T12:00:00Z",
            "carbsG": 45,
            "caloriesKcal": None,
            "proteinG": None,
            "fatG": None,
        }
    ]

    result = analyze_three_day_nutrition(
        meal_logs
    )

    assert (
        result["dataQuality"][
            "hasIncompleteNutrition"
        ]
        is True
    )

    assert (
        result["dataQuality"][
            "missingByNutrient"
        ]["caloriesKcal"]
        is True
    )


def test_invalid_analysis_period():
    meal_logs = [
        {
            "eatenAt": "2026-12-03T12:00:00Z",
            "caloriesKcal": 500,
            "carbsG": 50,
            "proteinG": 20,
            "fatG": 15,
        }
    ]

    with pytest.raises(
        ValueError,
        match="3-day or 7-day",
    ):
        analyze_nutrition_period(
            meal_logs,
            days=5,
        )


def test_empty_meal_history():
    with pytest.raises(
        ValueError,
        match="Meal history cannot be empty",
    ):
        analyze_three_day_nutrition([])


def _meal(eaten_at, calories=600):
    return {
        "eatenAt": eaten_at,
        "caloriesKcal": calories,
        "carbsG": 60,
        "proteinG": 30,
        "fatG": 20,
    }


def test_days_without_records_do_not_lower_the_average():
    result = analyze_seven_day_nutrition(
        [
            _meal("2026-12-20T08:00:00Z", 400),
            _meal("2026-12-20T18:00:00Z", 800),
            _meal("2026-12-22T12:00:00Z", 1000),
        ]
    )

    assert result["daysWithMeals"] == 2
    assert result["dailyAverages"]["caloriesKcal"] == 1100.0
    assert result["periodTotals"]["caloriesKcal"] == 2200.0


def test_period_ends_on_the_given_day():
    result = analyze_nutrition_period(
        [
            _meal("2026-12-19T12:00:00Z"),
            _meal("2026-12-22T12:00:00Z"),
        ],
        days=7,
        period_end=date(2026, 12, 26),
    )

    assert result["startDate"] == "2026-12-20"
    assert result["endDate"] == "2026-12-26"
    assert result["mealCount"] == 1


def test_no_meal_in_the_given_period():
    with pytest.raises(ValueError):
        analyze_nutrition_period(
            [_meal("2026-12-01T12:00:00Z")],
            days=3,
            period_end=date(2026, 12, 26),
        )


def test_days_follow_the_time_zone_of_the_meal():
    result = analyze_nutrition_period(
        [_meal("2026-12-26T01:30:00+03:00")],
        days=3,
        period_end=date(2026, 12, 26),
    )

    assert result["dailyNutrition"][-1]["mealCount"] == 1
