from typing import Dict


NUTRIENTS = (
    "caloriesKcal",
    "carbsG",
    "proteinG",
    "fatG",
)


def _calculate_change(
    previous: float,
    current: float,
) -> Dict:
    """
    Calculate absolute and percentage change between
    two nutrition values.
    """

    absolute_change = current - previous

    if previous == 0:
        percentage_change = None
    else:
        percentage_change = (
            absolute_change / previous
        ) * 100

    if absolute_change > 0:
        direction = "INCREASED"
    elif absolute_change < 0:
        direction = "DECREASED"
    else:
        direction = "UNCHANGED"

    return {
        "previous": round(previous, 2),
        "current": round(current, 2),
        "absoluteChange": round(
            absolute_change,
            2,
        ),
        "percentageChange": (
            round(percentage_change, 2)
            if percentage_change is not None
            else None
        ),
        "direction": direction,
    }


def compare_nutrition_periods(
    previous_summary: Dict,
    current_summary: Dict,
) -> Dict:
    """
    Compare two nutrition-analysis periods.

    Both summaries must represent periods of the same
    length, such as two consecutive 3-day periods or
    two consecutive 7-day periods.

    The comparison is descriptive only and does not
    classify changes as medically good or bad.
    """

    if not previous_summary or not current_summary:
        raise ValueError(
            "Both nutrition summaries are required."
        )

    previous_days = previous_summary.get(
        "periodDays"
    )
    current_days = current_summary.get(
        "periodDays"
    )

    if previous_days not in (3, 7):
        raise ValueError(
            "Previous summary must represent a "
            "3-day or 7-day period."
        )

    if current_days not in (3, 7):
        raise ValueError(
            "Current summary must represent a "
            "3-day or 7-day period."
        )

    if previous_days != current_days:
        raise ValueError(
            "Nutrition periods must have the "
            "same duration."
        )

    previous_totals = previous_summary.get(
        "periodTotals",
        {},
    )

    current_totals = current_summary.get(
        "periodTotals",
        {},
    )

    changes = {}

    for nutrient in NUTRIENTS:
        if (
            nutrient not in previous_totals
            or nutrient not in current_totals
        ):
            raise ValueError(
                f"Missing nutrition value: {nutrient}."
            )

        previous_value = float(
            previous_totals[nutrient]
        )
        current_value = float(
            current_totals[nutrient]
        )

        if previous_value < 0 or current_value < 0:
            raise ValueError(
                f"{nutrient} cannot be negative."
            )

        changes[nutrient] = _calculate_change(
            previous=previous_value,
            current=current_value,
        )

    # The totals fall when fewer days were logged, so
    # the averages per logged day are compared as well.
    previous_averages = previous_summary.get(
        "dailyAverages"
    )
    current_averages = current_summary.get(
        "dailyAverages"
    )

    average_changes = {}

    if previous_averages and current_averages:
        average_changes = {
            nutrient: _calculate_change(
                previous=float(
                    previous_averages[nutrient]
                ),
                current=float(
                    current_averages[nutrient]
                ),
            )
            for nutrient in NUTRIENTS
        }

    incomplete_data = (
        previous_summary
        .get("dataQuality", {})
        .get(
            "hasIncompleteNutrition",
            False,
        )
        or current_summary
        .get("dataQuality", {})
        .get(
            "hasIncompleteNutrition",
            False,
        )
    )

    return {
        "status": "SUCCESS",
        "periodDays": current_days,
        "previousPeriod": {
            "startDate": previous_summary.get(
                "startDate"
            ),
            "endDate": previous_summary.get(
                "endDate"
            ),
            "daysWithMeals": previous_summary.get(
                "daysWithMeals"
            ),
        },
        "currentPeriod": {
            "startDate": current_summary.get(
                "startDate"
            ),
            "endDate": current_summary.get(
                "endDate"
            ),
            "daysWithMeals": current_summary.get(
                "daysWithMeals"
            ),
        },
        "changes": changes,
        "dailyAverageChanges": average_changes,
        "dataQuality": {
            "hasIncompleteNutrition": (
                incomplete_data
            ),
        },
        "purpose": "nutrition_period_comparison",
        "disclaimer": (
            "This comparison describes changes in "
            "logged or estimated nutrition data. "
            "An increase or decrease is not classified "
            "as medically good or bad and does not "
            "provide diagnosis, treatment, or medication "
            "dosing advice."
        ),
    }
