using LanClip.App;

namespace LanClip.UI;

/// <summary>Callbacks the shell provides to pages. Pages never touch tray or host lifecycle directly.</summary>
public sealed class PageContext
{
    public AppHost Host { get; }
    public Action<ShellPage> Navigate { get; }
    public Action<string, object?[]?, bool, int> ShowStatus { get; }

    public PageContext(AppHost host, Action<ShellPage> navigate, Action<string, object?[]?, bool, int> showStatus)
    {
        Host = host;
        Navigate = navigate;
        ShowStatus = showStatus;
    }
}

/// <summary>Base for the three content pages hosted by the shell. Pages are created once and shown/hidden.</summary>
public abstract class ShellPageControl : UserControl
{
    protected ShellPageControl()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        DoubleBuffered = true;
        AutoScaleMode = AutoScaleMode.None;
        BackColor = Theme.Paper;
        ForeColor = Theme.Ink;
        Font = Theme.FontBody;
        Dock = DockStyle.Fill;
        Visible = false;
        Margin = new Padding(0);
        Padding = new Padding(0);
        TabStop = false;
    }

    /// <summary>Re-reads localized strings. The shell calls this after a language switch.</summary>
    public abstract void ApplyLocalization();

    /// <summary>Called when the page becomes the visible page (no services are touched).</summary>
    public virtual void OnActivated() { }

    /// <summary>Called by the shell timer (500 ms) while this page is visible. Cheap state sync only.</summary>
    public virtual void RefreshView() { }
}
