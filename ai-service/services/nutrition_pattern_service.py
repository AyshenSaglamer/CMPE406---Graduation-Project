from statistics import mean
from typing import Dict, List


NUTRIENTS = (
    "caloriesKcal",
    "carbsG",
    "proteinG",
    "fatG",
)


def _calculate_variability(
    values: List[float],
) -> Dict:
    """
    Describe day-to-day variability without assigning
    a medical interpretation.
    """

    if not values:
        return {
            "average": 0.0,
            "range": 0.0,
            "relativeRangePercent": None,
        }

    average = mean(values)
    value_range = max(values) - min(values)

    relative_range = (
        (value_range / average) * 100
        if average > 0
        else None
    )

    return {
        "average": round(average, 2),
        "range": round(value_range, 2),
        "relativeRangePercent": (
            round(relative_range, 2)
            if relative_range is not None
            else None
        ),
    }


def detect_nutrition_patterns(
    nutrition_summary: Dict,
) -> Dict:
    """
    Detect descriptive nutrition patterns from a
    3-day or 7-day nutrition analysis.

    Patterns describe logged or estimated data only.
    They are not medical classifications.
    """

    if not nutrition_summary:
        raise ValueError(
            "Nutrition summary is required."
        )

    period_days = nutrition_summary.get(
        "periodDays"
    )

    if period_days not in (3, 7):
        raise ValueError(
            "Nutrition pattern detection requires "
            "a 3-day or 7-day analysis."
        )

    daily_nutrition = nutrition_summary.get(
        "dailyNutrition"
    )

    if not daily_nutrition:
        raise ValueError(
            "Daily nutrition data is required."
        )

    days_with_meals = [
        day
        for day in daily_nutrition
        if day.get("mealCount", 0) > 0
    ]

    days_without_meals = [
        day["date"]
        for day in daily_nutrition
        if day.get("mealCount", 0) == 0
    ]

    nutrient_variability = {}

    for nutrient in NUTRIENTS:
        values = [
            float(day[nutrient])
            for day in days_with_meals
            if day.get(nutrient) is not None
        ]

        nutrient_variability[nutrient] = (
            _calculate_variability(values)
        )

    carbohydrate_values = [
        float(day["carbsG"])
        for day in days_with_meals
        if day.get("carbsG") is not None
    ]

    repeated_carbohydrate_days = []

    if carbohydrate_values:
        average_carbs = mean(
            carbohydrate_values
        )

        tolerance = max(
            average_carbs * 0.10,
            5.0,
        )

        for index, first_day in enumerate(
            days_with_meals
        ):
            for second_day in days_with_meals[
                index + 1:
            ]:
                difference = abs(
                    float(first_day["carbsG"])
                    - float(second_day["carbsG"])
                )

                if difference <= tolerance:
                    repeated_carbohydrate_days.append(
                        {
                            "firstDate": first_day["date"],
                            "secondDate": second_day["date"],
                            "differenceG": round(
                                difference,
                                2,
                            ),
                        }
                    )

    observations = []

    if days_without_meals:
        observations.append(
            (
                f"{len(days_without_meals)} day(s) in the "
                "analysis period contain no logged meals."
            )
        )

    if repeated_carbohydrate_days:
        observations.append(
            (
                "Similar recorded daily carbohydrate "
                "totals were observed on multiple days."
            )
        )

    incomplete = (
        nutrition_summary
        .get("dataQuality", {})
        .get(
            "hasIncompleteNutrition",
            False,
        )
    )

    if incomplete:
        observations.append(
            (
                "Some nutrition information is incomplete, "
                "so detected patterns should be interpreted "
                "with additional caution."
            )
        )

    if not observations:
        observations.append(
            (
                "No repeated descriptive nutrition pattern "
                "was identified from the available records."
            )
        )

    return {
        "status": "SUCCESS",
        "periodDays": period_days,
        "daysWithLoggedMeals": len(
            days_with_meals
        ),
        "daysWithoutLoggedMeals": (
            days_without_meals
        ),
        "nutrientVariability": (
            nutrient_variability
        ),
        "repeatedCarbohydratePattern": {
            "detected": bool(
                repeated_carbohydrate_days
            ),
            "matchingDays": (
                repeated_carbohydrate_days
            ),
        },
        "observations": observations,
        "dataQuality": {
            "hasIncompleteNutrition": incomplete,
        },
        "purpose": "nutrition_pattern_detection",
        "disclaimer": (
            "Detected patterns describe logged or estimated "
            "nutrition data only. They do not indicate that "
            "a nutrition pattern is medically good or bad "
            "and do not provide diagnosis, treatment, or "
            "medication dosing advice."
        ),
    }
