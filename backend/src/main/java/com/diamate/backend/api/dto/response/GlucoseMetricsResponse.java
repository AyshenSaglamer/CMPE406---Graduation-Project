package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;

/**
 * Last 14 days of glucose readings (v_glucose_metrics_14d). Without readings: readings and daysWithData are 0 and the
 * rest is null. gmiPct and cvPct are only meaningful with enough data (see readings and daysWithData).
 */
public record GlucoseMetricsResponse(int readings, int daysWithData, BigDecimal meanMgdl, BigDecimal sdMgdl,
        BigDecimal cvPct, BigDecimal gmiPct, BigDecimal pctBelow54, BigDecimal pctBelow70,
        BigDecimal pctInRange70To180, BigDecimal pctAbove180, BigDecimal pctAbove250) {

    public static GlucoseMetricsResponse empty() {
        return new GlucoseMetricsResponse(0, 0, null, null, null, null, null, null, null, null, null);
    }
}
