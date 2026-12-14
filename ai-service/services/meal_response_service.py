from datetime import datetime
from typing import Dict, List, Optional


DEFAULT_PRE_MEAL_WINDOW_MINUTES = 60
DEFAULT_POST_MEAL_MINUTES = 120
DEFAULT_POST_TOLERANCE_MINUTES = 30


def _parse_datetime(value) -> datetime:
    """
    Convert an ISO timestamp or datetime object
    into a datetime instance.
    """

    if isinstance(value, datetime):
        return value

    if isinstance(value, str):
        return datetime.fromisoformat(
            value.replace("Z", "+00:00")
        )

    raise ValueError(
        "Timestamp must be a datetime or ISO string."
    )


def _find_pre_meal_glucose(
    meal_time: datetime,
    glucose_logs: List[Dict],
    window_minutes: int,
) -> Optional[Dict]:
    """
    Find the closest glucose measurement at or before
    the meal within the configured pre-meal window.
    """

    candidates = []

    for log in glucose_logs:
        measurement_time = _parse_datetime(
            log["measurementTime"]
        )

        difference_minutes = (
            meal_time - measurement_time
        ).total_seconds() / 60

        if (
            0 <= difference_minutes
            <= window_minutes
        ):
            candidates.append(
                (
                    difference_minutes,
                    log,
                    measurement_time,
                )
            )

    if not candidates:
        return None

    _, log, measurement_time = min(
        candidates,
        key=lambda item: item[0],
    )

    return {
        "valueMgDl": float(
            log["glucoseValue"]
        ),
        "measurementTime": (
            measurement_time.isoformat()
        ),
    }


def _find_post_meal_glucose(
    meal_time: datetime,
    glucose_logs: List[Dict],
    target_minutes: int,
    tolerance_minutes: int,
) -> Optional[Dict]:
    """
    Find the glucose measurement closest to the
    configured post-meal target time.
    """

    candidates = []

    for log in glucose_logs:
        measurement_time = _parse_datetime(
            log["measurementTime"]
        )

        minutes_after_meal = (
            measurement_time - meal_time
        ).total_seconds() / 60

        distance_from_target = abs(
            minutes_after_meal - target_minutes
        )

        if (
            minutes_after_meal >= 0
            and distance_from_target
            <= tolerance_minutes
        ):
            candidates.append(
                (
                    distance_from_target,
                    log,
                    measurement_time,
                    minutes_after_meal,
                )
            )

    if not candidates:
        return None

    (
        _,
        log,
        measurement_time,
        minutes_after_meal,
    ) = min(
        candidates,
        key=lambda item: item[0],
    )

    return {
        "valueMgDl": float(
            log["glucoseValue"]
        ),
        "measurementTime": (
            measurement_time.isoformat()
        ),
        "minutesAfterMeal": round(
            minutes_after_meal,
            1,
        ),
    }


def analyze_meal_response(
    meal: Dict,
    glucose_logs: List[Dict],
    pre_meal_window_minutes: int = (
        DEFAULT_PRE_MEAL_WINDOW_MINUTES
    ),
    post_meal_minutes: int = (
        DEFAULT_POST_MEAL_MINUTES
    ),
    post_tolerance_minutes: int = (
        DEFAULT_POST_TOLERANCE_MINUTES
    ),
) -> Dict:
    """
    Describe the observed glucose change around one
    logged meal.

    This function reports historical observations only.
    It does not predict future glucose response and does
    not establish that the meal caused the observed change.
    """

    if not meal:
        raise ValueError(
            "Meal data is required."
        )

    if not glucose_logs:
        return {
            "status": "NOT_ENOUGH_DATA",
            "message": (
                "No glucose measurements are available "
                "for meal response analysis."
            ),
        }

    meal_time = _parse_datetime(
        meal.get("eatenAt")
    )

    pre_meal = _find_pre_meal_glucose(
        meal_time=meal_time,
        glucose_logs=glucose_logs,
        window_minutes=pre_meal_window_minutes,
    )

    post_meal = _find_post_meal_glucose(
        meal_time=meal_time,
        glucose_logs=glucose_logs,
        target_minutes=post_meal_minutes,
        tolerance_minutes=(
            post_tolerance_minutes
        ),
    )

    if pre_meal is None or post_meal is None:
        return {
            "status": "NOT_ENOUGH_DATA",
            "mealTime": meal_time.isoformat(),
            "preMealMeasurementFound": (
                pre_meal is not None
            ),
            "postMealMeasurementFound": (
                post_meal is not None
            ),
            "message": (
                "Suitable glucose measurements were "
                "not available before and after this meal."
            ),
            "purpose": (
                "historical_meal_response_observation"
            ),
        }

    glucose_change = (
        post_meal["valueMgDl"]
        - pre_meal["valueMgDl"]
    )

    return {
        "status": "SUCCESS",
        "mealTime": meal_time.isoformat(),
        "meal": {
            "id": meal.get("id"),
            "carbsG": meal.get("carbsG"),
            "caloriesKcal": meal.get(
                "caloriesKcal"
            ),
            "proteinG": meal.get(
                "proteinG"
            ),
            "fatG": meal.get("fatG"),
        },
        "preMealGlucose": pre_meal,
        "postMealGlucose": post_meal,
        "observedChangeMgDl": round(
            glucose_change,
            2,
        ),
        "purpose": (
            "historical_meal_response_observation"
        ),
        "disclaimer": (
            "This result describes an observed historical "
            "glucose change around a logged meal. It does "
            "not establish that the meal caused the change, "
            "does not predict future glucose response, and "
            "does not provide diagnosis, treatment, or "
            "medication dosing advice."
        ),
    }
