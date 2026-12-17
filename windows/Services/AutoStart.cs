using Microsoft.Win32;

namespace LanClip.Services;

public static class AutoStart
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string ValueName = "LanClip";

    public static string ExecutablePath
    {
        get
        {
            var process = Environment.ProcessPath;
            if (!string.IsNullOrWhiteSpace(process) &&
                !Path.GetFileName(process).Equals("dotnet.exe", StringComparison.OrdinalIgnoreCase))
            {
                return process;
            }
            return Application.ExecutablePath;
        }
    }

    public static void SetEnabled(bool enabled)
    {
        using var key = Registry.CurrentUser.OpenSubKey(RunKey, writable: true)
                        ?? throw new InvalidOperationException("cannot open HKCU Run key");
        if (enabled)
        {
            key.SetValue(ValueName, $"\"{ExecutablePath}\" --minimized", RegistryValueKind.String);
        }
        else
        {
            key.DeleteValue(ValueName, throwOnMissingValue: false);
        }
    }
}
