import pytest

from services.nutrition_weekly_summary_service import (
    build_weekly_nutrition_summary,
)


def _weekly_summary(incomplete=False):
    return {
        "status": "SUCCESS",
        "periodDays": 7,
        "startDate": "2026-11-27",
        "endDate": "2026-12-03",
        "mealCount": 4,
        "dailyNutrition": [
            {
                "date": "2026-11-27",
                "mealCount": 1,
                "caloriesKcal": 500.0,
                "carbsG": 50.0,
                "proteinG": 25.0,
                "fatG": 15.0,
            },
            {
                "date": "2026-11-28",
                "mealCount": 0,
                "caloriesKcal": 0.0,
                "carbsG": 0.0,
                "proteinG": 0.0,
                "fatG": 0.0,
            },
            {
                "date": "2026-11-29",
                "mealCount": 1,
                "caloriesKcal": 700.0,
                "carbsG": 80.0,
                "proteinG": 35.0,
                "fatG": 25.0,
            },
            {
                "date": "2026-11-30",
                "mealCount": 0,
                "caloriesKcal": 0.0,
                "carbsG": 0.0,
                "proteinG": 0.0,
                "fatG": 0.0,
            },
            {
                "date": "2026-12-01",
                "mealCount": 1,
                "caloriesKcal": 600.0,
                "carbsG": 60.0,
                "proteinG": 30.0,
                "fatG": 20.0,
            },
            {
                "date": "2026-12-02",
                "mealCount": 0,
                "caloriesKcal": 0.0,
                "carbsG": 0.0,
                "proteinG": 0.0,
                "fatG": 0.0,
            },
            {
                "date": "2026-12-03",
                "mealCount": 1,
                "caloriesKcal": 800.0,
                "carbsG": 70.0,
                "proteinG": 40.0,
                "fatG": 30.0,
            },
        ],
        "dailyAverages": {
            "caloriesKcal": 371.43,
            "carbsG": 37.14,
            "proteinG": 18.57,
            "fatG": 12.86,
        },
        "dataQuality": {
            "hasIncompleteNutrition": incomplete,
        },
    }


def test_build_weekly_nutrition_summary():
    result = build_weekly_nutrition_summary(
        _weekly_summary()
    )

    assert result["status"] == "SUCCESS"
    assert result["periodDays"] == 7
    assert result["mealCount"] == 4

    assert (
        result["highlights"][
            "highestCarbohydrateDay"
        ]["date"]
        == "2026-11-29"
    )

    assert (
        result["highlights"][
            "highestEnergyDay"
        ]["date"]
        == "2026-12-03"
    )

    assert len(result["summaryMessages"]) == 7


def test_incomplete_data_adds_warning_message():
    result = build_weekly_nutrition_summary(
        _weekly_summary(incomplete=True)
    )

    assert (
        result["dataQuality"][
            "hasIncompleteNutrition"
        ]
        is True
    )

    assert any(
        "incomplete nutrition" in message
        for message in result["summaryMessages"]
    )


def test_three_day_summary_is_rejected():
    summary = _weekly_summary()
    summary["periodDays"] = 3

    with pytest.raises(
        ValueError,
        match="7-day nutrition analysis",
    ):
        build_weekly_nutrition_summary(
            summary
        )


def test_empty_summary_is_rejected():
    with pytest.raises(
        ValueError,
        match="Nutrition summary is required",
    ):
        build_weekly_nutrition_summary({})


def test_missing_daily_nutrition_is_rejected():
    summary = _weekly_summary()
    summary["dailyNutrition"] = []

    with pytest.raises(
        ValueError,
        match="Daily nutrition data is required",
    ):
        build_weekly_nutrition_summary(
            summary
        )
