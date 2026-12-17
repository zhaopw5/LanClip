using System.Security.Cryptography;
using System.Text;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.ComponentModel;
using LanClip.Core;
using LanClip.Services;
using LanClip.UI;

namespace LanClip;

internal static class Program
{
    private const int AsfwAny = -1;

    /// <summary>Set by the settings dialog when the user asks to restart with administrator rights.</summary>
    internal static bool RestartElevatedRequested { get; set; }

    [DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int dwProcessId);

    [STAThread]
    private static void Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        var options = LaunchOptions.Parse(args);
        var dataDir = string.IsNullOrWhiteSpace(options.DataDir) ? AppPaths.DefaultDataDir : options.DataDir!;

        AppPaths paths;
        try
        {
            paths = new AppPaths(dataDir);
        }
        catch (Exception ex)
        {
            MessageBox.Show($"LanClip cannot create its data folder:\n{dataDir}\n\n{ex.Message}", "LanClip", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        Logs.Init(paths);
        Logs.App.Info($"LanClip {ClipServer.AppVersion} starting; dataDir={paths.DataDir}; pid={Environment.ProcessId}; os={Environment.OSVersion.VersionString}");
        var settingsStore = new SettingsStore(paths);
        if (options.Port is int portOverride && portOverride is >= 1024 and <= 65535)
        {
            settingsStore.Current.Port = portOverride;
            Logs.App.Info($"using ephemeral --port override {portOverride} (not written until a setting is saved)");
        }
        L10n.Init(settingsStore.Current.Language);

        var mutexName = "Local\\LanClip_" + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(paths.DataDir)))[..20];
        var showEventName = mutexName + "_show";

        // First check for an existing instance without taking ownership. A second launch simply asks
        // the running instance to show its window, so a missing/hidden tray icon can never strand us.
        var alreadyRunning = Mutex.TryOpenExisting(mutexName, out var existingMutex);
        existingMutex?.Dispose();
        if (alreadyRunning)
        {
            SignalExistingInstance(showEventName);
            return;
        }

        using var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, showEventName, out _);
        using var mutex = new Mutex(initiallyOwned: true, mutexName, out var createdNew);
        if (!createdNew)
        {
            // Lost a race with another launch after the pre-check: signal it and exit.
            try
            {
                AllowSetForegroundWindow(AsfwAny);
                showEvent.Set();
            }
            catch
            {
                // Best effort.
            }
            return;
        }

        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (_, e) =>
        {
            Logs.App.Exception("UI thread exception", e.Exception);
            try
            {
                AppDialog.ShowInfo(null, L10n.T("windows.error.title"), e.Exception.Message);
            }
            catch
            {
                // Best effort; the log already has the details.
            }
        };
        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
        {
            Logs.App.Error($"Unhandled exception: {e.ExceptionObject}");
        };
        TaskScheduler.UnobservedTaskException += (_, e) =>
        {
            Logs.App.Error($"Unobserved task exception: {e.Exception}");
            e.SetObserved();
        };

        try
        {
            Application.Run(new MainForm(options, settingsStore, paths, showEvent));
        }
        catch (Exception ex)
        {
            Logs.App.Exception("fatal startup error", ex);
            try
            {
                AppDialog.ShowInfo(null, L10n.T("windows.error.title"), ex.Message);
            }
            catch
            {
                // Best effort.
            }
        }
        finally
        {
            Logs.App.Info("process exit");
            try { showEvent.Dispose(); } catch { /* ignore */ }
            try { mutex.ReleaseMutex(); } catch { /* ignore */ }
            try { mutex.Dispose(); } catch { /* ignore */ }
        }

        if (RestartElevatedRequested)
        {
            Logs.App.Info("user requested an elevated restart from settings; launching LanClip as administrator");
            if (!TryRelaunchElevated(args))
            {
                Logs.App.Warn("elevated restart was cancelled or unavailable; LanClip has exited and can be started manually");
                try
                {
                    AppDialog.ShowInfo(null, L10n.T("windows.tray_prompt.title"), L10n.T("windows.error.elevate_cancelled"));
                }
                catch
                {
                    // Best effort; the log already has the details.
                }
            }
        }

        // WinForms' SystemEvents helper thread and any in-flight Kestrel shutdown are not worth
        // waiting for at this point. All app data and logs are written synchronously, so make sure
        // the process really ends and releases the single-instance mutex.
        Environment.Exit(0);
    }

    private static void SignalExistingInstance(string showEventName)
    {
        try
        {
            using var showEvent = EventWaitHandle.OpenExisting(showEventName);
            AllowSetForegroundWindow(AsfwAny);
            showEvent.Set();
            Logs.App.Info("another LanClip instance is already running; asked it to show its window and exiting");
        }
        catch (Exception ex)
        {
            // Existing instances from older builds don't expose the activation channel.
            Logs.App.Warn($"could not signal the existing LanClip instance: {ex.GetType().Name}: {ex.Message}");
            AppDialog.ShowInfo(null, L10n.T("windows.single_instance_title"), L10n.T("windows.single_instance_body"));
        }
    }

    private static bool TryRelaunchElevated(string[] args)
    {
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = AutoStart.ExecutablePath,
                Arguments = string.Join(" ", args.Select(QuoteArgument)),
                Verb = "runas",
                UseShellExecute = true,
                WorkingDirectory = AppContext.BaseDirectory,
            };
            var process = Process.Start(psi);
            return process is not null;
        }
        catch (Win32Exception ex)
        {
            // 1223 = ERROR_CANCELLED (user clicked No on the UAC prompt).
            Logs.App.Info($"elevated restart was not started (Win32 error {ex.NativeErrorCode}: {ex.Message})");
            return false;
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"elevated restart failed: {ex.GetType().Name}: {ex.Message}");
            return false;
        }
    }

    private static string QuoteArgument(string argument)
    {
        if (argument.Length == 0) return "\"\"";
        if (!argument.Any(char.IsWhiteSpace) && !argument.Contains('"')) return argument;
        var builder = new StringBuilder("\"");
        var backslashes = 0;
        foreach (var c in argument)
        {
            if (c == '\\')
            {
                backslashes++;
                continue;
            }
            if (c == '"')
            {
                builder.Append('\\', backslashes * 2 + 1);
                builder.Append('"');
                backslashes = 0;
                continue;
            }
            if (backslashes > 0)
            {
                builder.Append('\\', backslashes);
                backslashes = 0;
            }
            builder.Append(c);
        }
        if (backslashes > 0) builder.Append('\\', backslashes * 2);
        builder.Append('"');
        return builder.ToString();
    }
}
