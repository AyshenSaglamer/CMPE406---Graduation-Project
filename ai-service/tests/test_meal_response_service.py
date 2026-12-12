import pytest

from services.meal_response_service import (
    analyze_meal_response,
)


def _meal():
    return {
        "id": 101,
        "eatenAt": "2026-12-03T12:00:00",
        "carbsG": 60.0,
        "caloriesKcal": 550.0,
        "proteinG": 30.0,
        "fatG": 20.0,
    }


def test_meal_response_success():
    glucose_logs = [
        {
            "measurementTime": "2026-12-03T11:45:00",
            "glucoseValue": 110,
        },
        {
            "measurementTime": "2026-12-03T14:00:00",
            "glucoseValue": 145,
        },
    ]

    result = analyze_meal_response(
        _meal(),
        glucose_logs,
    )

    assert result["status"] == "SUCCESS"

    assert (
        result["preMealGlucose"]["valueMgDl"]
        == 110
    )

    assert (
        result["postMealGlucose"]["valueMgDl"]
        == 145
    )

    assert result["observedChangeMgDl"] == 35.0

    assert (
        result["postMealGlucose"][
            "minutesAfterMeal"
        ]
        == 120.0
    )


def test_closest_pre_meal_measurement_is_used():
    glucose_logs = [
        {
            "measurementTime": "2026-12-03T11:10:00",
            "glucoseValue": 105,
        },
        {
            "measurementTime": "2026-12-03T11:50:00",
            "glucoseValue": 115,
        },
        {
            "measurementTime": "2026-12-03T14:00:00",
            "glucoseValue": 140,
        },
    ]

    result = analyze_meal_response(
        _meal(),
        glucose_logs,
    )

    assert (
        result["preMealGlucose"]["valueMgDl"]
        == 115
    )

    assert result["observedChangeMgDl"] == 25.0


def test_closest_post_meal_target_is_used():
    glucose_logs = [
        {
            "measurementTime": "2026-12-03T11:50:00",
            "glucoseValue": 110,
        },
        {
            "measurementTime": "2026-12-03T13:40:00",
            "glucoseValue": 135,
        },
        {
            "measurementTime": "2026-12-03T14:05:00",
            "glucoseValue": 150,
        },
    ]

    result = analyze_meal_response(
        _meal(),
        glucose_logs,
    )

    assert (
        result["postMealGlucose"]["valueMgDl"]
        == 150
    )

    assert result["observedChangeMgDl"] == 40.0


def test_missing_post_meal_measurement():
    glucose_logs = [
        {
            "measurementTime": "2026-12-03T11:45:00",
            "glucoseValue": 110,
        },
    ]

    result = analyze_meal_response(
        _meal(),
        glucose_logs,
    )

    assert result["status"] == "NOT_ENOUGH_DATA"

    assert (
        result["preMealMeasurementFound"]
        is True
    )

    assert (
        result["postMealMeasurementFound"]
        is False
    )


def test_no_glucose_logs():
    result = analyze_meal_response(
        _meal(),
        [],
    )

    assert result["status"] == "NOT_ENOUGH_DATA"


def test_missing_meal_is_rejected():
    with pytest.raises(
        ValueError,
        match="Meal data is required",
    ):
        analyze_meal_response(
            {},
            [
                {
                    "measurementTime":
                        "2026-12-03T14:00:00",
                    "glucoseValue": 145,
                }
            ],
        )


def test_meal_response_safety_disclaimer():
    glucose_logs = [
        {
            "measurementTime": "2026-12-03T11:45:00",
            "glucoseValue": 110,
        },
        {
            "measurementTime": "2026-12-03T14:00:00",
            "glucoseValue": 145,
        },
    ]

    result = analyze_meal_response(
        _meal(),
        glucose_logs,
    )

    disclaimer = result["disclaimer"].lower()

    assert (
        result["purpose"]
        == "historical_meal_response_observation"
    )
    assert "does not establish" in disclaimer
    assert "does not predict future" in disclaimer
    assert "does not provide diagnosis" in disclaimer
    assert "treatment" in disclaimer
    assert "medication dosing advice" in disclaimer
