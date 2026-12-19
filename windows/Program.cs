using System.Security.Cryptography;
using System.Text;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using LanClip.App;
using LanClip.Core;
using LanClip.Services;
using LanClip.UI;

namespace LanClip;

internal static class Program
{
    private const int AsfwAny = -1;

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
        if (!string.IsNullOrEmpty(AppPaths.InstalledDataDirError))
        {
            // Do not silently ignore a damaged/unreadable installed marker: the fallback location is
            // used, but the reason is recorded in app.log for troubleshooting.
            Logs.App.Warn($"installed marker resolution failed; using dataDir={paths.DataDir}: {AppPaths.InstalledDataDirError}");
        }
        if (!string.IsNullOrEmpty(AppPaths.PortableDataDirProbeError))
        {
            // Portable probe failure (folder blocked / write / cleanup) falls back to LocalAppData;
            // keep the classified reason in app.log (05-R4).
            Logs.App.Warn($"portable data directory probe failed; using dataDir={paths.DataDir}: {AppPaths.PortableDataDirProbeError}");
        }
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

        AppHost? host = null;
        try
        {
            // Composition root: shared services + clipboard module + legacy v1 host + Signal Paper shell.
            host = new AppHost(options, paths, settingsStore, showEvent);
            Application.Run(host.Shell);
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
            try
            {
                host?.Dispose();
            }
            catch (Exception ex)
            {
                try { Logs.App.Warn($"AppHost dispose: {ex.GetType().Name}: {ex.Message}"); } catch { /* ignore */ }
            }
            Logs.App.Info("process exit");
            try { showEvent.Dispose(); } catch { /* ignore */ }
            try { mutex.ReleaseMutex(); } catch { /* ignore */ }
            try { mutex.Dispose(); } catch { /* ignore */ }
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

}
