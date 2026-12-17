using System.Drawing.Drawing2D;
using LanClip.Core;

namespace LanClip.UI;

public static class AppDialog
{
    public static void ShowInfo(IWin32Window? owner, string title, string message, string buttonKey = "common.ok")
    {
        using var dialog = new MessageDialogForm(title, message, L10n.T(buttonKey), null);
        dialog.ShowDialog(owner);
    }

    public static bool Confirm(IWin32Window? owner, string title, string message, string confirmKey, string cancelKey = "common.cancel")
    {
        using var dialog = new MessageDialogForm(title, message, L10n.T(confirmKey), L10n.T(cancelKey));
        return dialog.ShowDialog(owner) == DialogResult.OK;
    }
}

internal sealed class MessageDialogForm : Form
{
    private readonly RoundedButton _primary;
    private readonly RoundedButton? _secondary;

    public MessageDialogForm(string title, string message, string primaryText, string? secondaryText)
    {
        Text = title;
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        BackColor = Theme.Surface;
        Font = Theme.FontBody;
        DoubleBuffered = true;
        KeyPreview = true;
        Icon = null;
        ShowIcon = false;
        CreateHandle();

        var pad = Theme.S(this, 26);
        var width = Theme.S(this, 472);
        var innerWidth = width - pad * 2;
        var titleHeight = Theme.S(this, 30);
        var lineHeight = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + Theme.S(this, 3);
        var lines = TextLayout.WrapLines(message, Theme.FontBody, innerWidth, 50);
        var bodyHeight = Math.Max(Theme.S(this, 24), lines.Count * lineHeight + Theme.S(this, 2));
        var buttonHeight = Theme.S(this, 36);
        var gapAfterTitle = Theme.S(this, 6);
        var gapAfterBody = Theme.S(this, 24);
        var clientHeight = pad + titleHeight + gapAfterTitle + bodyHeight + gapAfterBody + buttonHeight + pad - Theme.S(this, 4);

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

        var buttonY = clientHeight - pad - buttonHeight + Theme.S(this, 2);
        _primary = new RoundedButton
        {
            Text = primaryText,
            FitToText = true,
            HorizontalPadding = 18,
            MinTextWidth = Theme.S(this, 86),
            Height = buttonHeight,
            CornerRadius = Theme.S(this, 9),
            BackColor = Theme.Surface,
            FillColor = secondaryText is null ? Theme.Accent : Theme.Accent,
            HoverColor = Theme.AccentHover,
            PressedColor = Theme.AccentPressed,
            DialogResult = DialogResult.OK,
        };
        _primary.FitWidth();
        _primary.Location = new Point(width - pad - _primary.Width, buttonY);
        Controls.Add(_primary);
        AcceptButton = _primary;

        if (secondaryText is not null)
        {
            _secondary = new RoundedButton
            {
                Text = secondaryText,
                FitToText = true,
                HorizontalPadding = 18,
                MinTextWidth = Theme.S(this, 78),
                Height = buttonHeight,
                CornerRadius = Theme.S(this, 9),
                BackColor = Theme.Surface,
                FillColor = Color.FromArgb(241, 245, 249),
                HoverColor = Color.FromArgb(229, 237, 248),
                PressedColor = Color.FromArgb(214, 226, 242),
                TextColor = Theme.TextSecondary,
                DisabledFillColor = Color.FromArgb(241, 245, 249),
                DisabledTextColor = Theme.Muted,
                DialogResult = DialogResult.Cancel,
            };
            _secondary.FitWidth();
            _secondary.Location = new Point(_primary.Left - Theme.S(this, 10) - _secondary.Width, buttonY);
            Controls.Add(_secondary);
            CancelButton = _secondary;
        }
        else
        {
            CancelButton = _primary;
        }

        ClientSize = new Size(width, clientHeight);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        // A small brand accent along the top edge.
        using var brush = new LinearGradientBrush(new Rectangle(0, 0, Math.Max(1, Width), Math.Max(1, Theme.S(this, 4))), Theme.Accent, Theme.Teal, 0f);
        e.Graphics.FillRectangle(brush, 0, 0, Width, Theme.S(this, 4));
    }
}
