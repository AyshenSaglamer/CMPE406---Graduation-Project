from typing import Dict


def build_weekly_nutrition_summary(
    nutrition_summary: Dict,
) -> Dict:
    """
    Build a human-readable descriptive summary from
    a 7-day nutrition analysis.

    The summary describes logged or estimated nutrition
    data only. It does not classify nutrition patterns
    as medically good or bad.
    """

    if not nutrition_summary:
        raise ValueError(
            "Nutrition summary is required."
        )

    if nutrition_summary.get("periodDays") != 7:
        raise ValueError(
            "Weekly nutrition summary requires "
            "a 7-day nutrition analysis."
        )

    daily_nutrition = nutrition_summary.get(
        "dailyNutrition"
    )

    daily_averages = nutrition_summary.get(
        "dailyAverages"
    )

    if not daily_nutrition:
        raise ValueError(
            "Daily nutrition data is required."
        )

    if not daily_averages:
        raise ValueError(
            "Daily nutrition averages are required."
        )

    meal_count = nutrition_summary.get(
        "mealCount",
        0,
    )

    logged_days = sum(
        1
        for day in daily_nutrition
        if day.get("mealCount", 0) > 0
    )

    summary_messages = [
        (
            f"{meal_count} meal"
            f"{'' if meal_count == 1 else 's'} "
            "were included in the 7-day analysis."
        ),
        (
            f"Meals were logged on {logged_days} "
            "of the 7 days."
        ),
        (
            "Average energy on days with logged meals was "
            f"{daily_averages['caloriesKcal']:.2f} kcal."
        ),
        (
            "Average carbohydrate on days with logged meals was "
            f"{daily_averages['carbsG']:.2f} g."
        ),
        (
            "Average protein on days with logged meals was "
            f"{daily_averages['proteinG']:.2f} g."
        ),
        (
            "Average fat on days with logged meals was "
            f"{daily_averages['fatG']:.2f} g."
        ),
    ]

    days_with_meals = [
        day
        for day in daily_nutrition
        if day.get("mealCount", 0) > 0
    ]

    highest_carbohydrate_day = None
    highest_energy_day = None

    if days_with_meals:
        highest_carbohydrate_day = max(
            days_with_meals,
            key=lambda day: day["carbsG"],
        )

        highest_energy_day = max(
            days_with_meals,
            key=lambda day: day["caloriesKcal"],
        )

        summary_messages.append(
            (
                "The highest recorded daily carbohydrate "
                "total occurred on "
                f"{highest_carbohydrate_day['date']} "
                f"({highest_carbohydrate_day['carbsG']:.2f} g)."
            )
        )

        summary_messages.append(
            (
                "The highest recorded daily energy total "
                "occurred on "
                f"{highest_energy_day['date']} "
                f"({highest_energy_day['caloriesKcal']:.2f} kcal)."
            )
        )

    data_quality = nutrition_summary.get(
        "dataQuality",
        {},
    )

    incomplete = data_quality.get(
        "hasIncompleteNutrition",
        False,
    )

    if incomplete:
        summary_messages.append(
            (
                "Some meals contain incomplete nutrition "
                "information, so the weekly totals and "
                "averages may be underestimated."
            )
        )

    return {
        "status": "SUCCESS",
        "periodDays": 7,
        "startDate": nutrition_summary.get(
            "startDate"
        ),
        "endDate": nutrition_summary.get(
            "endDate"
        ),
        "mealCount": meal_count,
        "dailyAverages": daily_averages,
        "highlights": {
            "highestCarbohydrateDay": (
                highest_carbohydrate_day
            ),
            "highestEnergyDay": (
                highest_energy_day
            ),
        },
        "summaryMessages": summary_messages,
        "dataQuality": {
            "hasIncompleteNutrition": incomplete,
        },
        "purpose": "weekly_nutrition_summary",
        "disclaimer": (
            "This summary describes patterns in logged "
            "or estimated nutrition data. Nutrition values "
            "may be approximate or incomplete. The summary "
            "does not provide medical diagnosis, treatment, "
            "or medication dosing advice."
        ),
    }
