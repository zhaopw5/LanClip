using System.Diagnostics;
using System.Drawing.Drawing2D;
using LanClip.Core;

namespace LanClip.UI;

public sealed class SettingsDialog : Form
{
    private readonly AppSettings _current;
    private readonly AppPaths _paths;
    private readonly Func<AppSettings, Task<(bool ok, string? error)>> _apply;
    private readonly TextBox _nameBox;
    private readonly NumericUpDown _portBox;
    private readonly ComboBox _languageCombo;
    private readonly CheckBox _autoStartCheck;
    private readonly Label _errorLabel;
    private readonly RoundedButton _saveButton;
    private readonly RoundedButton _cancelButton;
    private readonly RoundedButton _exitButton;
    private readonly RoundedButton _elevateButton;
    private readonly RoundedButton _openDirButton;
    private readonly TextBox _dataDirBox;
    private readonly string _elevationHint;
    private bool _busy;

    /// <summary>Set when the user chose "Quit LanClip" inside the settings dialog.</summary>
    public bool ExitRequested { get; private set; }

    /// <summary>Set when the user asked to restart with administrator rights (to enable the tray icon).</summary>
    public bool ElevateRequested { get; private set; }

    public SettingsDialog(AppSettings current, AppPaths paths, Func<AppSettings, Task<(bool ok, string? error)>> apply, bool allowElevatedRestart = false)
    {
        _current = current.Clone();
        _paths = paths;
        _apply = apply;
        _elevationHint = allowElevatedRestart ? L10n.T("windows.settings.elevated_hint") : "";

        Text = L10n.T("windows.settings.title");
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
        CreateHandle();
        ClientSize = new Size(Theme.S(this, 600), Theme.S(this, 604));
        Icon = null;
        ShowIcon = false;

        int S(int n) => Theme.S(this, n);
        var pad = S(24);
        var width = ClientSize.Width;

        Controls.Add(MakeLabel(L10n.T("windows.settings.title"), Theme.FontH1, Theme.Text, pad, S(18), S(540), S(32)));
        Controls.Add(MakeLabel(L10n.T("windows.settings.subtitle"), Theme.FontSmall, Theme.Muted, pad, S(52), S(552), S(34)));

        // Left column: PC name + language.
        Controls.Add(MakeLabel(L10n.T("windows.settings.device_name"), Theme.FontSmallBold, Theme.TextSecondary, pad, S(94), S(264), S(20)));
        _nameBox = new TextBox
        {
            AutoSize = false,
            Font = Theme.FontBody,
            BorderStyle = BorderStyle.FixedSingle,
            BackColor = Theme.Surface,
            ForeColor = Theme.Text,
            MaxLength = 32,
            Text = _current.ServerName,
            Bounds = new Rectangle(pad, S(114), S(264), S(34)),
        };
        Controls.Add(_nameBox);
        Controls.Add(MakeLabel(L10n.T("windows.settings.device_name_hint"), Theme.FontTiny, Theme.Muted, pad, S(154), S(264), S(32)));

        Controls.Add(MakeLabel(L10n.T("windows.settings.language"), Theme.FontSmallBold, Theme.TextSecondary, pad, S(196), S(264), S(20)));
        _languageCombo = new ComboBox
        {
            DropDownStyle = ComboBoxStyle.DropDownList,
            FlatStyle = FlatStyle.Flat,
            Font = Theme.FontBody,
            BackColor = Theme.Surface,
            ForeColor = Theme.Text,
            Bounds = new Rectangle(pad, S(216), S(200), S(34)),
            IntegralHeight = false,
            DropDownHeight = S(160),
        };
        var selectedLanguage = 0;
        for (var i = 0; i < L10n.Languages.Count; i++)
        {
            _languageCombo.Items.Add(L10n.Languages[i].Name);
            if (L10n.Languages[i].Code.Equals(L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase)) selectedLanguage = i;
        }
        _languageCombo.SelectedIndex = selectedLanguage;
        Controls.Add(_languageCombo);
        Controls.Add(MakeLabel(L10n.T("windows.settings.language_hint"), Theme.FontTiny, Theme.Muted, pad, S(256), S(264), S(28)));

        // Right column: port + autostart.
        var right = S(312);
        Controls.Add(MakeLabel(L10n.T("windows.settings.port"), Theme.FontSmallBold, Theme.TextSecondary, right, S(94), S(264), S(20)));
        _portBox = new NumericUpDown
        {
            Font = Theme.FontBody,
            BorderStyle = BorderStyle.FixedSingle,
            Minimum = 1024,
            Maximum = 65535,
            Value = Math.Clamp(_current.Port, 1024, 65535),
            ThousandsSeparator = false,
            Bounds = new Rectangle(right, S(114), S(130), S(34)),
            TextAlign = HorizontalAlignment.Left,
        };
        Controls.Add(_portBox);
        Controls.Add(MakeLabel(L10n.T("windows.settings.port_hint"), Theme.FontTiny, Theme.Muted, right, S(154), S(264), S(34)));

        _autoStartCheck = new CheckBox
        {
            AutoSize = true,
            Text = L10n.T("windows.settings.autostart"),
            Font = Theme.FontBody,
            ForeColor = Theme.Text,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            Checked = _current.AutoStart,
            FlatStyle = FlatStyle.Standard,
            Cursor = Cursors.Hand,
            Location = new Point(right, S(202)),
        };
        Controls.Add(_autoStartCheck);
        Controls.Add(MakeLabel(L10n.T("windows.settings.autostart_hint"), Theme.FontTiny, Theme.Muted, right, S(232), S(264), S(36)));

        // Data directory.
        Controls.Add(MakeLabel(L10n.T("windows.settings.data_dir"), Theme.FontSmallBold, Theme.TextSecondary, pad, S(288), S(552), S(20)));
        var openBtnWidth = S(100);
        _dataDirBox = new TextBox
        {
            AutoSize = false,
            ReadOnly = true,
            TabStop = false,
            Font = Theme.FontSmall,
            BorderStyle = BorderStyle.FixedSingle,
            BackColor = Theme.SurfaceSoft,
            ForeColor = Theme.TextSecondary,
            Text = _paths.DataDir,
            Bounds = new Rectangle(pad, S(308), width - pad * 2 - openBtnWidth - S(8), S(34)),
        };
        Controls.Add(_dataDirBox);
        _openDirButton = new RoundedButton
        {
            Text = L10n.T("windows.settings.open_data_dir"),
            FitToText = true,
            HorizontalPadding = 14,
            Height = S(34),
            CornerRadius = S(9),
            FillColor = Color.FromArgb(241, 245, 249),
            HoverColor = Color.FromArgb(229, 237, 248),
            PressedColor = Color.FromArgb(214, 226, 242),
            TextColor = Theme.TextSecondary,
            BackColor = Theme.Surface,
        };
        _openDirButton.FitWidth();
        _openDirButton.Width = openBtnWidth;
        _openDirButton.Location = new Point(width - pad - openBtnWidth, S(308));
        _openDirButton.Click += (_, _) => OpenDataFolder();
        Controls.Add(_openDirButton);

        // Network help panel.
        var help = new CardPanel
        {
            BackColor = Theme.SurfaceSoft,
            BorderColor = Theme.Border,
            CornerRadius = S(14),
            Bounds = new Rectangle(pad, S(356), width - pad * 2, S(158)),
        };
        var helpTitle = MakeLabel(L10n.T("windows.settings.network_title"), Theme.FontBodyBold, Theme.Text, S(16), S(12), width - pad * 2 - S(32), S(24));
        helpTitle.BackColor = Theme.SurfaceSoft;
        help.Controls.Add(helpTitle);
        var helpBody = MakeLabel(L10n.T("windows.settings.network_body"), Theme.FontTiny, Theme.TextSecondary, S(16), S(38), width - pad * 2 - S(32), S(108));
        helpBody.BackColor = Theme.SurfaceSoft;
        help.Controls.Add(helpBody);
        Controls.Add(help);

        _errorLabel = new Label
        {
            AutoSize = false,
            Font = Theme.FontSmall,
            ForeColor = allowElevatedRestart ? Theme.TextSecondary : Theme.Danger,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            Bounds = new Rectangle(pad, S(524), width - pad * 2, S(24)),
            Visible = allowElevatedRestart,
            Text = _elevationHint,
            TextAlign = ContentAlignment.MiddleLeft,
        };
        Controls.Add(_errorLabel);

        var buttonHeight = S(36);
        var buttonY = S(556);
        _saveButton = new RoundedButton
        {
            Text = L10n.T("windows.settings.save"),
            FitToText = true,
            HorizontalPadding = 20,
            MinTextWidth = S(112),
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Theme.Accent,
            HoverColor = Theme.AccentHover,
            PressedColor = Theme.AccentPressed,
            BackColor = Theme.Surface,
        };
        _saveButton.FitWidth();
        _saveButton.Location = new Point(width - pad - _saveButton.Width, buttonY);
        _saveButton.Click += async (_, _) => await SaveAsync();
        Controls.Add(_saveButton);
        AcceptButton = _saveButton;

        _cancelButton = new RoundedButton
        {
            Text = L10n.T("windows.settings.cancel"),
            FitToText = true,
            HorizontalPadding = 18,
            MinTextWidth = S(78),
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Color.FromArgb(241, 245, 249),
            HoverColor = Color.FromArgb(229, 237, 248),
            PressedColor = Color.FromArgb(214, 226, 242),
            TextColor = Theme.TextSecondary,
            BackColor = Theme.Surface,
            DialogResult = DialogResult.Cancel,
        };
        _cancelButton.FitWidth();
        _cancelButton.Location = new Point(_saveButton.Left - S(10) - _cancelButton.Width, buttonY);
        Controls.Add(_cancelButton);
        CancelButton = _cancelButton;

        _exitButton = new RoundedButton
        {
            Text = L10n.T("windows.settings.quit"),
            FitToText = true,
            HorizontalPadding = 16,
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Theme.DangerSoft,
            HoverColor = Color.FromArgb(254, 226, 226),
            PressedColor = Color.FromArgb(252, 203, 203),
            TextColor = Theme.Danger,
            BackColor = Theme.Surface,
            DisabledFillColor = Color.FromArgb(248, 250, 252),
            DisabledTextColor = Theme.Muted,
        };
        _exitButton.FitWidth();
        _exitButton.Location = new Point(pad, buttonY);
        _exitButton.Click += (_, _) =>
        {
            if (_busy) return;
            ExitRequested = true;
            DialogResult = DialogResult.Cancel;
            Close();
        };
        Controls.Add(_exitButton);

        _elevateButton = new RoundedButton
        {
            Text = L10n.T("windows.settings.restart_elevated"),
            FitToText = true,
            HorizontalPadding = 14,
            Height = buttonHeight,
            CornerRadius = S(9),
            FillColor = Theme.AccentSoft,
            HoverColor = Theme.AccentSoftHover,
            PressedColor = Color.FromArgb(205, 224, 255),
            TextColor = Theme.Accent,
            BackColor = Theme.Surface,
            DisabledFillColor = Color.FromArgb(241, 245, 249),
            DisabledTextColor = Theme.Muted,
            Visible = allowElevatedRestart,
        };
        _elevateButton.FitWidth();
        _elevateButton.Location = new Point(_exitButton.Right + S(10), buttonY);
        _elevateButton.Click += (_, _) =>
        {
            if (_busy) return;
            ElevateRequested = true;
            DialogResult = DialogResult.Cancel;
            Close();
        };
        Controls.Add(_elevateButton);
    }

    private static Label MakeLabel(string text, Font font, Color color, int x, int y, int width, int height) => new()
    {
        AutoSize = false,
        Text = text,
        Font = font,
        ForeColor = color,
        BackColor = Theme.Surface,
        UseMnemonic = false,
        Bounds = new Rectangle(x, y, width, height),
        TextAlign = ContentAlignment.TopLeft,
    };

    private void OpenDataFolder()
    {
        try
        {
            Process.Start(new ProcessStartInfo { FileName = _paths.DataDir, UseShellExecute = true });
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"open data folder failed: {ex.GetType().Name}: {ex.Message}");
            ShowError(L10n.F("windows.settings.open_dir_failed", ex.Message));
        }
    }

    private void ShowError(string message)
    {
        _errorLabel.ForeColor = Theme.Danger;
        _errorLabel.Text = message;
        _errorLabel.Visible = true;
    }

    private async Task SaveAsync()
    {
        if (_busy) return;
        HideError();
        var name = _nameBox.Text.Trim();
        if (name.Length == 0 || name.Length > 32)
        {
            ShowError(L10n.T("windows.settings.invalid_name"));
            _nameBox.Focus();
            return;
        }
        var port = (int)_portBox.Value;
        if (port < 1024 || port > 65535)
        {
            ShowError(L10n.T("windows.settings.invalid_port"));
            _portBox.Focus();
            return;
        }
        var languageIndex = _languageCombo.SelectedIndex;
        var language = languageIndex >= 0 && languageIndex < L10n.Languages.Count ? L10n.Languages[languageIndex].Code : L10n.CurrentLanguage;
        var draft = _current.Clone();
        draft.ServerName = name;
        draft.Port = port;
        draft.Language = language;
        draft.AutoStart = _autoStartCheck.Checked;

        SetBusy(true);
        try
        {
            var (ok, error) = await _apply(draft);
            if (!ok)
            {
                ShowError(error ?? L10n.T("windows.error.copy_failed"));
                return;
            }
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex)
        {
            Logs.App.Exception("settings apply failed", ex);
            ShowError(ex.Message);
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void HideError()
    {
        _errorLabel.ForeColor = Theme.TextSecondary;
        _errorLabel.Text = _elevationHint;
        _errorLabel.Visible = _elevationHint.Length > 0;
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        _saveButton.Enabled = !busy;
        _cancelButton.Enabled = !busy;
        _exitButton.Enabled = !busy;
        _elevateButton.Enabled = !busy;
        _openDirButton.Enabled = !busy;
        _portBox.Enabled = !busy;
        _nameBox.Enabled = !busy;
        _languageCombo.Enabled = !busy;
        _autoStartCheck.Enabled = !busy;
        UseWaitCursor = busy;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var brush = new LinearGradientBrush(new Rectangle(0, 0, Math.Max(1, Width), Math.Max(1, Theme.S(this, 4))), Theme.Accent, Theme.Teal, 0f);
        e.Graphics.FillRectangle(brush, 0, 0, Width, Theme.S(this, 4));
    }
}
