import pytest

from services.nutrition_comparison_service import (
    compare_nutrition_periods,
)


def _summary(
    days,
    calories,
    carbs,
    protein,
    fat,
    incomplete=False,
):
    return {
        "periodDays": days,
        "startDate": "2026-12-01",
        "endDate": "2026-12-03",
        "periodTotals": {
            "caloriesKcal": calories,
            "carbsG": carbs,
            "proteinG": protein,
            "fatG": fat,
        },
        "dataQuality": {
            "hasIncompleteNutrition": incomplete,
        },
    }


def test_compare_three_day_nutrition_periods():
    previous = _summary(
        3,
        calories=1500,
        carbs=180,
        protein=75,
        fat=60,
    )

    current = _summary(
        3,
        calories=1650,
        carbs=162,
        protein=75,
        fat=66,
    )

    result = compare_nutrition_periods(
        previous,
        current,
    )

    assert result["status"] == "SUCCESS"
    assert result["periodDays"] == 3

    calories = result["changes"]["caloriesKcal"]

    assert calories["absoluteChange"] == 150.0
    assert calories["percentageChange"] == 10.0
    assert calories["direction"] == "INCREASED"

    carbs = result["changes"]["carbsG"]

    assert carbs["absoluteChange"] == -18.0
    assert carbs["percentageChange"] == -10.0
    assert carbs["direction"] == "DECREASED"

    protein = result["changes"]["proteinG"]

    assert protein["absoluteChange"] == 0.0
    assert protein["percentageChange"] == 0.0
    assert protein["direction"] == "UNCHANGED"


def test_zero_previous_value_has_no_percentage():
    previous = _summary(
        3,
        calories=0,
        carbs=0,
        protein=0,
        fat=0,
    )

    current = _summary(
        3,
        calories=500,
        carbs=50,
        protein=20,
        fat=15,
    )

    result = compare_nutrition_periods(
        previous,
        current,
    )

    calories = result["changes"]["caloriesKcal"]

    assert calories["absoluteChange"] == 500.0
    assert calories["percentageChange"] is None
    assert calories["direction"] == "INCREASED"


def test_incomplete_data_is_propagated():
    previous = _summary(
        7,
        3000,
        300,
        150,
        100,
        incomplete=True,
    )

    current = _summary(
        7,
        3200,
        310,
        160,
        105,
    )

    result = compare_nutrition_periods(
        previous,
        current,
    )

    assert (
        result["dataQuality"][
            "hasIncompleteNutrition"
        ]
        is True
    )


def test_period_lengths_must_match():
    previous = _summary(
        3,
        1500,
        150,
        75,
        50,
    )

    current = _summary(
        7,
        3500,
        350,
        175,
        120,
    )

    with pytest.raises(
        ValueError,
        match="same duration",
    ):
        compare_nutrition_periods(
            previous,
            current,
        )


def test_missing_nutrient_is_rejected():
    previous = _summary(
        3,
        1500,
        150,
        75,
        50,
    )

    current = _summary(
        3,
        1600,
        160,
        80,
        55,
    )

    del current["periodTotals"]["fatG"]

    with pytest.raises(
        ValueError,
        match="Missing nutrition value",
    ):
        compare_nutrition_periods(
            previous,
            current,
        )


def test_averages_per_logged_day_are_compared():
    previous = _summary(7, 9600, 1100, 500, 320)
    previous["dailyAverages"] = {
        "caloriesKcal": 1200,
        "carbsG": 150,
        "proteinG": 60,
        "fatG": 40,
    }
    previous["daysWithMeals"] = 7
    current = _summary(7, 3600, 450, 180, 120)
    current["dailyAverages"] = {
        "caloriesKcal": 1200,
        "carbsG": 150,
        "proteinG": 60,
        "fatG": 40,
    }
    current["daysWithMeals"] = 3

    result = compare_nutrition_periods(previous, current)

    assert (
        result["changes"]["caloriesKcal"]["direction"]
        == "DECREASED"
    )
    assert (
        result["dailyAverageChanges"]["caloriesKcal"][
            "direction"
        ]
        == "UNCHANGED"
    )
    assert result["currentPeriod"]["daysWithMeals"] == 3


def test_without_averages_only_the_totals_are_compared():
    result = compare_nutrition_periods(
        _summary(3, 1500, 180, 75, 60),
        _summary(3, 1650, 162, 75, 66),
    )

    assert result["dailyAverageChanges"] == {}
