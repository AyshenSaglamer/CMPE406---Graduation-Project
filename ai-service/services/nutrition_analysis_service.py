from collections import defaultdict
from datetime import datetime, timedelta
from typing import Dict, List


NUTRIENTS = (
    "caloriesKcal",
    "carbsG",
    "proteinG",
    "fatG",
)


def analyze_nutrition_period(
    meal_logs: List[Dict],
    days: int,
) -> Dict:
    """
    Analyze logged nutrition values over a 3-day or
    7-day period.

    Nutrition values may be incomplete because patients
    can log meals without complete nutrition information.

    The result is descriptive only and does not provide
    diagnosis, treatment, or medication advice.
    """

    if days not in (3, 7):
        raise ValueError(
            "Nutrition analysis supports only "
            "3-day or 7-day periods."
        )

    if not meal_logs:
        raise ValueError(
            "Meal history cannot be empty."
        )

    normalized_logs = []

    for meal in meal_logs:
        eaten_at = meal.get("eatenAt")

        if isinstance(eaten_at, str):
            eaten_at = datetime.fromisoformat(
                eaten_at.replace("Z", "+00:00")
            )

        if not isinstance(eaten_at, datetime):
            raise ValueError(
                "Each meal must contain a valid eatenAt value."
            )

        normalized_logs.append(
            {
                **meal,
                "eatenAt": eaten_at,
            }
        )

    latest_time = max(
        meal["eatenAt"]
        for meal in normalized_logs
    )

    start_time = latest_time - timedelta(
        days=days - 1
    )

    start_date = start_time.date()
    end_date = latest_time.date()

    selected_logs = [
        meal
        for meal in normalized_logs
        if start_date
        <= meal["eatenAt"].date()
        <= end_date
    ]

    daily_totals = defaultdict(
        lambda: {
            "caloriesKcal": 0.0,
            "carbsG": 0.0,
            "proteinG": 0.0,
            "fatG": 0.0,
            "mealCount": 0,
        }
    )

    available_values = {
        nutrient: 0
        for nutrient in NUTRIENTS
    }

    for meal in selected_logs:
        day_key = meal["eatenAt"].date().isoformat()

        daily_totals[day_key]["mealCount"] += 1

        for nutrient in NUTRIENTS:
            value = meal.get(nutrient)

            if value is None:
                continue

            if value < 0:
                raise ValueError(
                    f"{nutrient} cannot be negative."
                )

            daily_totals[day_key][nutrient] += float(
                value
            )

            available_values[nutrient] += 1

    daily_results = []

    current_date = start_date

    while current_date <= end_date:
        day_key = current_date.isoformat()
        totals = daily_totals[day_key]

        daily_results.append(
            {
                "date": day_key,
                "mealCount": totals["mealCount"],
                "caloriesKcal": round(
                    totals["caloriesKcal"], 2
                ),
                "carbsG": round(
                    totals["carbsG"], 2
                ),
                "proteinG": round(
                    totals["proteinG"], 2
                ),
                "fatG": round(
                    totals["fatG"], 2
                ),
            }
        )

        current_date += timedelta(days=1)

    period_totals = {
        nutrient: round(
            sum(
                day[nutrient]
                for day in daily_results
            ),
            2,
        )
        for nutrient in NUTRIENTS
    }

    daily_averages = {
        nutrient: round(
            period_totals[nutrient] / days,
            2,
        )
        for nutrient in NUTRIENTS
    }

    missing_data = {
        nutrient: (
            available_values[nutrient]
            < len(selected_logs)
        )
        for nutrient in NUTRIENTS
    }

    return {
        "status": "SUCCESS",
        "periodDays": days,
        "startDate": start_date.isoformat(),
        "endDate": end_date.isoformat(),
        "mealCount": len(selected_logs),
        "dailyNutrition": daily_results,
        "periodTotals": period_totals,
        "dailyAverages": daily_averages,
        "dataQuality": {
            "hasIncompleteNutrition": any(
                missing_data.values()
            ),
            "missingByNutrient": missing_data,
        },
        "purpose": "nutrition_history_analysis",
        "disclaimer": (
            "Nutrition values summarize logged or estimated "
            "meal data. They may be incomplete or approximate "
            "and do not provide medical diagnosis, treatment, "
            "or medication dosing advice."
        ),
    }


def analyze_three_day_nutrition(
    meal_logs: List[Dict],
) -> Dict:
    """Build a 3-day nutrition analysis."""

    return analyze_nutrition_period(
        meal_logs,
        days=3,
    )


def analyze_seven_day_nutrition(
    meal_logs: List[Dict],
) -> Dict:
    """Build a 7-day nutrition analysis."""

    return analyze_nutrition_period(
        meal_logs,
        days=7,
    )
