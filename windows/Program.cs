using System.Security.Cryptography;
using System.Text;
using LanClip.Core;
using LanClip.UI;

namespace LanClip;

internal static class Program
{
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
        using var mutex = new Mutex(initiallyOwned: true, mutexName, out var createdNew);
        if (!createdNew)
        {
            Logs.App.Info("another LanClip instance is already running for this data folder; exiting");
            AppDialog.ShowInfo(null, L10n.T("windows.single_instance_title"), L10n.T("windows.single_instance_body"));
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
            Application.Run(new MainForm(options, settingsStore, paths));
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
            try { mutex.ReleaseMutex(); } catch { /* ignore */ }
        }
    }
}
