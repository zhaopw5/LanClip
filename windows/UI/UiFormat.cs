using System.Globalization;
using LanClip.Core;

namespace LanClip.UI;

/// <summary>Localized, culture-aware formatting shared by the clipboard/device views.</summary>
public static class UiFormat
{
    public static string FormatBytes(long bytes)
    {
        if (bytes >= 1024 * 1024)
        {
            return (bytes / (1024.0 * 1024.0)).ToString("0.0", CultureInfo.CurrentCulture) + " MB";
        }
        if (bytes >= 1024)
        {
            return (bytes / 1024.0).ToString("0", CultureInfo.CurrentCulture) + " KB";
        }
        return Math.Max(0, bytes).ToString("N0", CultureInfo.CurrentCulture) + " B";
    }

    /// <summary>Today → localized short time; yesterday → "昨天 18:02"; older → localized short date+time.</summary>
    public static string FormatClipTime(DateTimeOffset time)
    {
        var local = time.ToLocalTime();
        var today = DateTime.Today;
        var t = local.ToString("t", CultureInfo.CurrentCulture);
        if (local.Date == today) return t;
        if (local.Date == today.AddDays(-1)) return L10n.T("windows.shell.yesterday") + " " + t;
        return local.ToString("g", CultureInfo.CurrentCulture);
    }

    /// <summary>Device "last seen" phrase based on real LastSeenAt values.</summary>
    public static string FormatDeviceActivity(long lastSeenAtMs)
    {
        if (lastSeenAtMs <= 0) return L10n.T("windows.connect.device_never_seen");
        var local = DateTimeOffset.FromUnixTimeMilliseconds(lastSeenAtMs).ToLocalTime();
        var age = DateTimeOffset.Now - local;
        if (age.TotalSeconds >= 0 && age.TotalSeconds < 90)
        {
            return L10n.T("windows.shell.active_now");
        }
        return L10n.F("windows.shell.device_last_seen", FormatClipTime(local));
    }
}
