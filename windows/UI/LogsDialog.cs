using System.Diagnostics;
using System.Drawing.Drawing2D;
using LanClip.Core;

namespace LanClip.UI;

public sealed class LogsDialog : Form
{
    private readonly AppPaths _paths;
    private readonly TextBox[] _logs = new TextBox[3];
    private readonly string[] _fileNames = { "app.log", "server.log", "clipboard.log" };
    private readonly RoundedButton _closeButton;

    public LogsDialog(AppPaths paths)
    {
        _paths = paths;
        Text = L10n.T("windows.logs.dialog_title");
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        BackColor = Theme.Surface;
        ForeColor = Theme.Text;
        Font = Theme.FontBody;
        DoubleBuffered = true;
        Icon = null;
        ShowIcon = false;
        CreateHandle();
        ClientSize = new Size(Theme.S(this, 840), Theme.S(this, 548));

        int S(int n) => Theme.S(this, n);
        var pad = S(24);
        var width = ClientSize.Width;

        Controls.Add(new Label
        {
            AutoSize = false,
            Text = L10n.T("windows.logs.dialog_title"),
            Font = Theme.FontH1,
            ForeColor = Theme.Text,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            Bounds = new Rectangle(pad, S(16), width - pad * 2, S(32)),
        });
        Controls.Add(new Label
        {
            AutoSize = false,
            Text = L10n.F("windows.logs.dialog_hint", _paths.LogsDir),
            Font = Theme.FontTiny,
            ForeColor = Theme.Muted,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            Bounds = new Rectangle(pad, S(50), width - pad * 2, S(72)),
        });

        var tabs = new TabControl
        {
            Font = Theme.FontSmallBold,
            Bounds = new Rectangle(pad, S(130), width - pad * 2, S(322)),
            Padding = new Point(S(14), S(5)),
        };
        for (var i = 0; i < _fileNames.Length; i++)
        {
            var page = new TabPage(_fileNames[i])
            {
                BackColor = Color.FromArgb(15, 23, 42),
                ForeColor = Color.FromArgb(226, 232, 240),
            };
            var box = new TextBox
            {
                Multiline = true,
                ReadOnly = true,
                WordWrap = false,
                ScrollBars = ScrollBars.Both,
                BorderStyle = BorderStyle.None,
                Font = Theme.FontMono,
                BackColor = Color.FromArgb(15, 23, 42),
                ForeColor = Color.FromArgb(226, 232, 240),
                Dock = DockStyle.Fill,
                ShortcutsEnabled = true,
            };
            page.Controls.Add(box);
            _logs[i] = box;
            tabs.TabPages.Add(page);
        }
        Controls.Add(tabs);

        var buttonHeight = S(36);
        var buttonY = S(478);
        var openButton = new RoundedButton
        {
            Text = L10n.T("windows.logs.open_folder"),
            FitToText = true,
            HorizontalPadding = 16,
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Theme.AccentSoft,
            HoverColor = Theme.AccentSoftHover,
            PressedColor = Color.FromArgb(205, 224, 255),
            TextColor = Theme.Accent,
            BackColor = Theme.Surface,
        };
        openButton.FitWidth();
        openButton.Location = new Point(pad, buttonY);
        openButton.Click += (_, _) => OpenLogsFolder();
        Controls.Add(openButton);

        _closeButton = new RoundedButton
        {
            Text = L10n.T("common.close"),
            FitToText = true,
            HorizontalPadding = 20,
            MinTextWidth = S(84),
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Theme.Accent,
            HoverColor = Theme.AccentHover,
            PressedColor = Theme.AccentPressed,
            BackColor = Theme.Surface,
            DialogResult = DialogResult.OK,
        };
        _closeButton.FitWidth();
        _closeButton.Location = new Point(width - pad - _closeButton.Width, buttonY);
        Controls.Add(_closeButton);
        CancelButton = _closeButton;

        var reloadButton = new RoundedButton
        {
            Text = L10n.T("windows.logs.reload"),
            FitToText = true,
            HorizontalPadding = 16,
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Color.FromArgb(241, 245, 249),
            HoverColor = Color.FromArgb(229, 237, 248),
            PressedColor = Color.FromArgb(214, 226, 242),
            TextColor = Theme.TextSecondary,
            BackColor = Theme.Surface,
        };
        reloadButton.FitWidth();
        reloadButton.Location = new Point(_closeButton.Left - S(10) - reloadButton.Width, buttonY);
        reloadButton.Click += (_, _) => LoadLogs();
        Controls.Add(reloadButton);
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        LoadLogs();
    }

    private void LoadLogs()
    {
        for (var i = 0; i < _fileNames.Length; i++)
        {
            var text = Logs.ReadTail(Path.Combine(_paths.LogsDir, _fileNames[i]), 160 * 1024);
            if (string.IsNullOrWhiteSpace(text)) text = L10n.T("windows.logs.empty");
            _logs[i].Text = text;
            _logs[i].SelectionStart = _logs[i].TextLength;
            _logs[i].SelectionLength = 0;
            _logs[i].ScrollToCaret();
        }
    }

    private void OpenLogsFolder()
    {
        try
        {
            Directory.CreateDirectory(_paths.LogsDir);
            Process.Start(new ProcessStartInfo { FileName = _paths.LogsDir, UseShellExecute = true });
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"open logs folder failed: {ex.GetType().Name}: {ex.Message}");
            AppDialog.ShowInfo(this, L10n.T("windows.logs.title"), L10n.F("windows.logs.open_failed", ex.Message));
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var brush = new LinearGradientBrush(new Rectangle(0, 0, Math.Max(1, Width), Math.Max(1, Theme.S(this, 4))), Theme.Accent, Theme.Teal, 0f);
        e.Graphics.FillRectangle(brush, 0, 0, Width, Theme.S(this, 4));
    }
}
