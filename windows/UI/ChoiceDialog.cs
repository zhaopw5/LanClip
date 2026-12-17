using System.Drawing.Drawing2D;

namespace LanClip.UI;

/// <summary>
/// Small modal action chooser with a vertical list of buttons. Used for the close prompt
/// (minimize to tray / minimize to taskbar / quit / restart as admin) and for the one-time
/// offer to restart elevated so the tray icon can appear.
/// </summary>
public sealed class ChoiceDialog : Form
{
    private readonly List<RoundedButton> _buttons = new();
    private readonly int _cancelIndex;

    public int SelectedIndex { get; private set; } = -1;

    private ChoiceDialog(string title, string message, IReadOnlyList<string> labels, int defaultIndex, int cancelIndex)
    {
        _cancelIndex = cancelIndex;
        Text = title;
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        ShowIcon = false;
        Icon = null;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Theme.Surface;
        Font = Theme.FontBody;
        DoubleBuffered = true;
        KeyPreview = true;
        CreateHandle();

        var pad = Theme.S(this, 26);
        var width = Theme.S(this, 540);
        var innerWidth = width - pad * 2;
        var titleHeight = Theme.S(this, 30);
        var gapAfterTitle = Theme.S(this, 6);
        var gapAfterBody = Theme.S(this, 18);
        var lineHeight = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + Theme.S(this, 3);
        var lines = TextLayout.WrapLines(message, Theme.FontBody, innerWidth, 50);
        var bodyHeight = Math.Max(Theme.S(this, 24), lines.Count * lineHeight + Theme.S(this, 2));
        var buttonHeight = Theme.S(this, 42);
        var gapButtons = Theme.S(this, 10);
        var buttonsHeight = labels.Count * buttonHeight + Math.Max(0, labels.Count - 1) * gapButtons;
        var clientHeight = pad + titleHeight + gapAfterTitle + bodyHeight + gapAfterBody + buttonsHeight + pad - Theme.S(this, 4);

        var titleLabel = new Label
        {
            AutoSize = false,
            Text = title,
            Font = Theme.FontH2,
            ForeColor = Theme.Text,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            Bounds = new Rectangle(pad, pad - Theme.S(this, 2), innerWidth, titleHeight),
            TextAlign = ContentAlignment.MiddleLeft,
        };
        var bodyLabel = new Label
        {
            AutoSize = false,
            Text = message,
            Font = Theme.FontBody,
            ForeColor = Theme.TextSecondary,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            Bounds = new Rectangle(pad, pad + titleHeight + gapAfterTitle, innerWidth, bodyHeight),
        };
        Controls.Add(titleLabel);
        Controls.Add(bodyLabel);

        var y = pad + titleHeight + gapAfterTitle + bodyHeight + gapAfterBody;
        var clampedDefault = Math.Clamp(defaultIndex, 0, Math.Max(0, labels.Count - 1));
        for (var i = 0; i < labels.Count; i++)
        {
            var index = i;
            var primary = i == 0;
            var button = new RoundedButton
            {
                Text = labels[i],
                FitToText = false,
                Height = buttonHeight,
                CornerRadius = Theme.S(this, 9),
                BackColor = Theme.Surface,
                FillColor = primary ? Theme.Accent : Color.FromArgb(241, 245, 249),
                HoverColor = primary ? Theme.AccentHover : Color.FromArgb(229, 237, 248),
                PressedColor = primary ? Theme.AccentPressed : Color.FromArgb(214, 226, 242),
                TextColor = primary ? Color.White : Theme.Text,
                DisabledFillColor = Color.FromArgb(241, 245, 249),
                DisabledTextColor = Theme.Muted,
                Bounds = new Rectangle(pad, y, innerWidth, buttonHeight),
            };
            button.Click += (_, _) =>
            {
                SelectedIndex = index;
                DialogResult = index == _cancelIndex ? DialogResult.Cancel : DialogResult.OK;
                Close();
            };
            _buttons.Add(button);
            Controls.Add(button);
            if (i == clampedDefault) AcceptButton = button;
            if (i == cancelIndex) CancelButton = button;
            y += buttonHeight + gapButtons;
        }
        ClientSize = new Size(width, clientHeight);
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        var index = AcceptButton is RoundedButton button ? _buttons.IndexOf(button) : 0;
        if (index >= 0 && index < _buttons.Count) _buttons[index].Focus();
    }

    public static int Show(IWin32Window? owner, string title, string message, IReadOnlyList<string> labels, int defaultIndex = 0, int cancelIndex = -1)
    {
        using var dialog = new ChoiceDialog(title, message, labels, defaultIndex, cancelIndex);
        dialog.ShowDialog(owner);
        return dialog.SelectedIndex;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var brush = new LinearGradientBrush(new Rectangle(0, 0, Math.Max(1, Width), Math.Max(1, Theme.S(this, 4))), Theme.Accent, Theme.Teal, 0f);
        e.Graphics.FillRectangle(brush, 0, 0, Width, Theme.S(this, 4));
    }
}
