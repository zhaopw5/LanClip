package com.lanclip.app;

import android.content.Context;

import java.text.DateFormat;
import java.util.Calendar;
import java.util.Date;

/**
 * Timestamp labels formatted with the system locale and the user's 12/24-hour preference
 * (android.text.format.DateFormat). No date pattern is hard-coded for a particular language.
 */
public final class TimeText {

    private TimeText() {
    }

    public static String format(Context context, long timestampMs) {
        if (timestampMs <= 0L) {
            return "";
        }
        long now = System.currentTimeMillis();
        if (now >= timestampMs && now - timestampMs < 60000L) {
            return I18n.get(context).t("common.now");
        }
        Date date = new Date(timestampMs);
        Calendar nowCal = Calendar.getInstance();
        Calendar thenCal = Calendar.getInstance();
        thenCal.setTime(date);
        boolean sameYear = nowCal.get(Calendar.YEAR) == thenCal.get(Calendar.YEAR);
        boolean sameDay = sameYear && nowCal.get(Calendar.DAY_OF_YEAR) == thenCal.get(Calendar.DAY_OF_YEAR);
        try {
            DateFormat time = android.text.format.DateFormat.getTimeFormat(context);
            if (sameDay) {
                return time.format(date);
            }
            DateFormat day = android.text.format.DateFormat.getDateFormat(context);
            if (sameYear) {
                return day.format(date) + " " + time.format(date);
            }
            return day.format(date) + " " + time.format(date);
        } catch (RuntimeException e) {
            return DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(date);
        }
    }
}
