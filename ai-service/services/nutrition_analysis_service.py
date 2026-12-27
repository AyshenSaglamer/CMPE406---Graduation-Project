from collections import defaultdict
from datetime import date, datetime, timedelta
from typing import Dict, List, Optional


NUTRIENTS = (
    "caloriesKcal",
    "carbsG",
    "proteinG",
    "fatG",
)


def analyze_nutrition_period(
    meal_logs: List[Dict],
    days: int,
    period_end: Optional[date] = None,
) -> Dict:
    """
    Analyze logged nutrition values over a 3-day or
    7-day period.

    The period ends on period_end (e.g. today), or on
    the day of the latest meal when it is not given.

    Daily averages count only the days with a logged
    meal: a day without records is not a day without
    food.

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

    end_date = period_end or max(
        meal["eatenAt"]
        for meal in normalized_logs
    ).date()

    start_date = end_date - timedelta(
        days=days - 1
    )

    selected_logs = [
        meal
        for meal in normalized_logs
        if start_date
        <= meal["eatenAt"].date()
        <= end_date
    ]

    if not selected_logs:
        raise ValueError(
            "At least one meal is needed in the period."
        )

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

    days_with_meals = sum(
        1
        for day in daily_results
        if day["mealCount"] > 0
    )

    daily_averages = {
        nutrient: round(
            period_totals[nutrient] / days_with_meals,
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
        "daysWithMeals": days_with_meals,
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
