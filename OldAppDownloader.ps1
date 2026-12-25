# 旧版应用下载助手（现代界面增强版）
# 依赖：同目录 ipatool.exe（majd/ipatool v2.8.3 定制版）、IpaPlistTool.cs
# 用法：双击 启动.cmd / 启动.lnk，或 powershell -ExecutionPolicy Bypass -File OldAppDownloader.ps1
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

# ---------------------------------------------------------------- 现代 WinForms UI 组件与 Win32 辅助

if (-not ('UiKit' -as [type])) {
    Add-Type -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class UiKit
{
    [DllImport("user32.dll")]
    private static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    private static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, string lParam);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr h);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr h, int n);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr h);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    private static extern bool DestroyIcon(IntPtr handle);

    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
    private static extern int SetWindowTheme(IntPtr hWnd, string pszSubAppName, string pszSubIdList);

    private const int EM_SETCUEBANNER = 0x1501;
    private const int DWMWA_BORDER_COLOR = 34;
    private const int DWMWA_CAPTION_COLOR = 35;

    public static void EnableDpiAwareness()
    {
        try
        {
            // DPI_AWARENESS_CONTEXT_SYSTEM_AWARE = -2（保证清晰不模糊且单屏缩放坐标稳定）
            if (!SetProcessDpiAwarenessContext(new IntPtr(-2)))
                SetProcessDPIAware();
        }
        catch
        {
            try { SetProcessDPIAware(); } catch { }
        }
    }

    public static float GetDpiScale()
    {
        try
        {
            using (Graphics g = Graphics.FromHwnd(IntPtr.Zero))
            {
                return Math.Max(1.0f, g.DpiX / 96.0f);
            }
        }
        catch { return 1.0f; }
    }

    public static void ApplyWin11Chrome(IntPtr hwnd, Color captionColor, Color borderColor)
    {
        if (hwnd == IntPtr.Zero) return;
        try
        {
            int cap = captionColor.R | (captionColor.G << 8) | (captionColor.B << 16);
            DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, ref cap, 4);
            int brd = borderColor.R | (borderColor.G << 8) | (borderColor.B << 16);
            DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, ref brd, 4);
        }
        catch { }
    }

    public static void SetCueBanner(TextBox tb, string text)
    {
        if (tb == null || !tb.IsHandleCreated) return;
        try { SendMessage(tb.Handle, EM_SETCUEBANNER, new IntPtr(1), text ?? ""); } catch { }
    }

    public static void ApplyDarkScrollbar(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero) return;
        try { SetWindowTheme(hwnd, "DarkMode_Explorer", null); } catch { }
    }

    public static GraphicsPath CreateRoundRect(RectangleF r, float radius)
    {
        GraphicsPath p = new GraphicsPath();
        float d = Math.Min(radius * 2f, Math.Min(r.Width, r.Height));
        if (d <= 0.5f) { p.AddRectangle(r); return p; }
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    public static Bitmap CreateAppBadgeBitmap(int size)
    {
        Bitmap bmp = new Bitmap(size, size);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);
            float pad = Math.Max(1f, size * 0.04f);
            RectangleF rect = new RectangleF(pad, pad, size - pad * 2f, size - pad * 2f);
            using (GraphicsPath path = CreateRoundRect(rect, size * 0.24f))
            using (LinearGradientBrush br = new LinearGradientBrush(rect, Color.FromArgb(14, 132, 255), Color.FromArgb(0, 92, 208), 90f))
            {
                g.FillPath(br, path);
            }
            float cx = size * 0.5f;
            float penW = Math.Max(2f, size * 0.095f);
            using (Pen pen = new Pen(Color.White, penW))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                // 向下下载箭头
                g.DrawLine(pen, cx, size * 0.24f, cx, size * 0.62f);
                g.DrawLines(pen, new PointF[] {
                    new PointF(size * 0.33f, size * 0.47f),
                    new PointF(cx, size * 0.64f),
                    new PointF(size * 0.67f, size * 0.47f)
                });
                // 底部托盘线
                g.DrawLine(pen, size * 0.28f, size * 0.76f, size * 0.72f, size * 0.76f);
            }
        }
        return bmp;
    }

    public static Icon CreateAppIcon()
    {
        using (Bitmap bmp = CreateAppBadgeBitmap(64))
        {
            IntPtr hIcon = bmp.GetHicon();
            try
            {
                Icon tmp = Icon.FromHandle(hIcon);
                return (Icon)tmp.Clone();
            }
            finally
            {
                DestroyIcon(hIcon);
            }
        }
    }

    public static Icon CreateAppIconFromFile(string icoPath)
    {
        try
        {
            if (!string.IsNullOrEmpty(icoPath) && System.IO.File.Exists(icoPath))
                return new Icon(icoPath);
        }
        catch { }
        return CreateAppIcon();
    }

    public static Bitmap CreateBrandBitmapFromFile(string icoPath, int size)
    {
        try
        {
            if (!string.IsNullOrEmpty(icoPath) && System.IO.File.Exists(icoPath))
            {
                byte[] all = System.IO.File.ReadAllBytes(icoPath);
                if (all.Length > 22 && all[0] == 0 && all[1] == 0 && all[2] == 1 && all[3] == 0)
                {
                    int count = BitConverter.ToUInt16(all, 4);
                    int bestOff = 0, bestLen = 0, bestW = -1;
                    for (int i = 0; i < count; i++)
                    {
                        int ent = 6 + i * 16;
                        if (ent + 16 > all.Length) break;
                        int w = all[ent] == 0 ? 256 : all[ent];
                        int len = (int)BitConverter.ToUInt32(all, ent + 8);
                        int off = (int)BitConverter.ToUInt32(all, ent + 12);
                        if (off + len <= all.Length && len >= 8 &&
                            all[off] == 0x89 && all[off + 1] == 0x50 && all[off + 2] == 0x4E && all[off + 3] == 0x47)
                        {
                            if (w >= bestW) { bestW = w; bestOff = off; bestLen = len; }
                        }
                    }
                    if (bestLen > 0)
                    {
                        using (System.IO.MemoryStream ms = new System.IO.MemoryStream(all, bestOff, bestLen))
                        using (Bitmap raw = (Bitmap)Image.FromStream(ms))
                        {
                            Bitmap outBmp = new Bitmap(size, size);
                            using (Graphics g = Graphics.FromImage(outBmp))
                            {
                                g.SmoothingMode = SmoothingMode.AntiAlias;
                                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                                g.Clear(Color.Transparent);
                                g.DrawImage(raw, 0, 0, size, size);
                            }
                            return outBmp;
                        }
                    }
                }
            }
        }
        catch { }
        return CreateAppBadgeBitmap(size);
    }

    public static Bitmap CreatePlaceholderAppIcon(int size)
    {
        Bitmap bmp = new Bitmap(size, size);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.White);
            RectangleF rect = new RectangleF(1f, 1f, size - 2f, size - 2f);
            using (GraphicsPath p = CreateRoundRect(rect, size * 0.22f))
            using (SolidBrush br = new SolidBrush(Color.FromArgb(241, 245, 249)))
            using (Pen pen = new Pen(Color.FromArgb(226, 232, 240), 1f))
            {
                g.FillPath(br, p);
                g.DrawPath(pen, p);
            }
            float cx = size * 0.5f;
            float w = Math.Max(2f, size * 0.06f);
            using (Pen pen = new Pen(Color.FromArgb(148, 163, 184), w))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                g.DrawLine(pen, cx, size * 0.30f, cx, size * 0.60f);
                g.DrawLines(pen, new PointF[] {
                    new PointF(size * 0.37f, size * 0.48f),
                    new PointF(cx, size * 0.61f),
                    new PointF(size * 0.63f, size * 0.48f)
                });
                g.DrawLine(pen, size * 0.32f, size * 0.72f, size * 0.68f, size * 0.72f);
            }
        }
        return bmp;
    }

    public static Bitmap CreateRoundedAppIcon(Image src, int size)
    {
        Bitmap bmp = new Bitmap(size, size);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.White);
            RectangleF rect = new RectangleF(0.5f, 0.5f, size - 1f, size - 1f);
            using (GraphicsPath p = CreateRoundRect(rect, size * 0.22f))
            {
                g.SetClip(p);
                g.DrawImage(src, 0, 0, size, size);
                g.ResetClip();
                using (Pen border = new Pen(Color.FromArgb(28, 15, 23, 42), 1f))
                {
                    g.DrawPath(border, p);
                }
            }
        }
        return bmp;
    }
}

public class ModernCardPanel : Panel
{
    public int Radius { get; set; }
    public Color FillColor { get; set; }
    public Color BorderColor { get; set; }
    public Color OuterBackColor { get; set; }

    public ModernCardPanel()
    {
        Radius = 10;
        FillColor = Color.White;
        BorderColor = Color.FromArgb(226, 232, 240);
        OuterBackColor = Color.FromArgb(243, 245, 248);
        BackColor = Color.White;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        // 由 OnPaint 完整绘制，避免缩放或滚动时残留底色边角
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        using (SolidBrush outer = new SolidBrush(OuterBackColor))
        {
            g.FillRectangle(outer, ClientRectangle);
        }
        RectangleF rect = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (GraphicsPath path = UiKit.CreateRoundRect(rect, Radius))
        using (SolidBrush fill = new SolidBrush(FillColor))
        using (Pen pen = new Pen(BorderColor, 1f))
        {
            g.FillPath(fill, path);
            g.DrawPath(pen, path);
        }
    }
}

public class ModernSplitterBar : Control
{
    public Color OuterBackColor { get; set; }
    public Color GripColor { get; set; }
    public Color GripHoverColor { get; set; }
    public bool IsDragging { get; set; }
    private bool _hover;

    public ModernSplitterBar()
    {
        OuterBackColor = Color.FromArgb(243, 245, 248);
        GripColor = Color.FromArgb(203, 213, 225);
        GripHoverColor = Color.FromArgb(0, 113, 227);
        Cursor = Cursors.SizeNS;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaintBackground(PaintEventArgs e) { }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (SolidBrush bg = new SolidBrush(OuterBackColor))
            g.FillRectangle(bg, ClientRectangle);

        float gw = (_hover || IsDragging) ? Math.Min(72f, Width * 0.2f) : 44f;
        float gh = Math.Max(3f, Math.Min(4f, Height * 0.4f));
        RectangleF pill = new RectangleF((Width - gw) / 2f, (Height - gh) / 2f, gw, gh);
        using (GraphicsPath path = UiKit.CreateRoundRect(pill, gh / 2f))
        using (SolidBrush br = new SolidBrush((_hover || IsDragging) ? GripHoverColor : GripColor))
        {
            g.FillPath(br, path);
        }
    }
}

public class ModernInputHost : Panel
{
    public int Radius { get; set; }
    public Color BorderColor { get; set; }
    public Color FocusBorderColor { get; set; }
    public Color OuterBackColor { get; set; }
    private bool _focused;

    public ModernInputHost()
    {
        Radius = 7;
        BorderColor = Color.FromArgb(203, 213, 225);
        FocusBorderColor = Color.FromArgb(0, 113, 227);
        OuterBackColor = Color.White;
        BackColor = Color.White;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
    }

    public void AttachTextBox(TextBox tb)
    {
        tb.BorderStyle = BorderStyle.None;
        tb.BackColor = BackColor;
        tb.Enter += (s, e) => { _focused = true; Invalidate(); };
        tb.Leave += (s, e) => { _focused = false; Invalidate(); };
        Controls.Add(tb);
        EventHandler layout = (s, e) =>
        {
            int padX = 10;
            int y = Math.Max(2, (Height - tb.PreferredHeight) / 2);
            tb.Location = new Point(padX, y);
            tb.Width = Math.Max(20, Width - padX * 2);
        };
        Resize += layout;
        HandleCreated += layout;
        Click += (s, e) => tb.Focus();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (SolidBrush outer = new SolidBrush(OuterBackColor))
            g.FillRectangle(outer, ClientRectangle);
        RectangleF rect = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (GraphicsPath path = UiKit.CreateRoundRect(rect, Radius))
        using (SolidBrush fill = new SolidBrush(BackColor))
        using (Pen pen = new Pen(_focused ? FocusBorderColor : BorderColor, _focused ? 1.5f : 1f))
        {
            g.FillPath(fill, path);
            g.DrawPath(pen, path);
        }
    }
}

public class ModernButton : Button
{
    public int Radius { get; set; }
    public Color NormalBack { get; set; }
    public Color HoverBack { get; set; }
    public Color PressBack { get; set; }
    public Color DisabledBack { get; set; }
    public Color NormalFore { get; set; }
    public Color DisabledFore { get; set; }
    public Color BorderCol { get; set; }
    public Color HoverBorderCol { get; set; }
    public Color OuterBackColor { get; set; }

    private bool _hover;
    private bool _down;

    public ModernButton()
    {
        Radius = 7;
        NormalBack = Color.White;
        HoverBack = Color.FromArgb(248, 250, 252);
        PressBack = Color.FromArgb(241, 245, 249);
        DisabledBack = Color.FromArgb(241, 245, 249);
        NormalFore = Color.FromArgb(30, 41, 59);
        DisabledFore = Color.FromArgb(148, 163, 184);
        BorderCol = Color.FromArgb(203, 213, 225);
        HoverBorderCol = Color.FromArgb(148, 163, 184);
        OuterBackColor = Color.Transparent;
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
    }

    public void ApplyPreset(string preset, Color outerBack)
    {
        OuterBackColor = outerBack;
        if (preset == "primary")
        {
            NormalBack = Color.FromArgb(0, 113, 227);
            HoverBack = Color.FromArgb(0, 98, 200);
            PressBack = Color.FromArgb(0, 82, 168);
            DisabledBack = Color.FromArgb(148, 192, 238);
            NormalFore = Color.White;
            DisabledFore = Color.FromArgb(240, 247, 255);
            BorderCol = Color.FromArgb(0, 113, 227);
            HoverBorderCol = Color.FromArgb(0, 98, 200);
        }
        else if (preset == "danger")
        {
            NormalBack = Color.White;
            HoverBack = Color.FromArgb(254, 242, 242);
            PressBack = Color.FromArgb(254, 226, 226);
            DisabledBack = Color.FromArgb(248, 250, 252);
            NormalFore = Color.FromArgb(220, 38, 38);
            DisabledFore = Color.FromArgb(180, 190, 200);
            BorderCol = Color.FromArgb(254, 202, 202);
            HoverBorderCol = Color.FromArgb(248, 113, 113);
        }
        else if (preset == "darkghost")
        {
            NormalBack = Color.FromArgb(36, 44, 56);
            HoverBack = Color.FromArgb(51, 65, 85);
            PressBack = Color.FromArgb(71, 85, 105);
            DisabledBack = Color.FromArgb(30, 37, 48);
            NormalFore = Color.FromArgb(203, 213, 225);
            DisabledFore = Color.FromArgb(100, 116, 139);
            BorderCol = Color.FromArgb(51, 65, 85);
            HoverBorderCol = Color.FromArgb(71, 85, 105);
        }
        else
        {
            NormalBack = Color.White;
            HoverBack = Color.FromArgb(248, 250, 252);
            PressBack = Color.FromArgb(241, 245, 249);
            DisabledBack = Color.FromArgb(248, 250, 252);
            NormalFore = Color.FromArgb(30, 41, 59);
            DisabledFore = Color.FromArgb(148, 163, 184);
            BorderCol = Color.FromArgb(203, 213, 225);
            HoverBorderCol = Color.FromArgb(148, 163, 184);
        }
        Invalidate();
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; _down = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { _down = true; Invalidate(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { _down = false; Invalidate(); base.OnMouseUp(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Color outer = OuterBackColor != Color.Transparent ? OuterBackColor : (Parent != null ? Parent.BackColor : SystemColors.Control);
        using (SolidBrush ob = new SolidBrush(outer)) g.FillRectangle(ob, ClientRectangle);

        Color bg = !Enabled ? DisabledBack : (_down ? PressBack : (_hover ? HoverBack : NormalBack));
        Color fg = !Enabled ? DisabledFore : NormalFore;
        Color bc = !Enabled ? Color.FromArgb(226, 232, 240) : (_hover ? HoverBorderCol : BorderCol);

        RectangleF rect = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (GraphicsPath path = UiKit.CreateRoundRect(rect, Radius))
        using (SolidBrush br = new SolidBrush(bg))
        using (Pen pen = new Pen(bc, 1f))
        {
            g.FillPath(br, path);
            g.DrawPath(pen, path);
        }

        TextRenderer.DrawText(g, Text, Font, ClientRectangle, fg,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
    }
}

public class ModernListView : ListView
{
    public ModernListView()
    {
        DoubleBuffered = true;
        BorderStyle = BorderStyle.None;
    }

    public void SetRowHeight(int px)
    {
        ImageList il = new ImageList();
        il.ImageSize = new Size(1, Math.Max(18, px));
        SmallImageList = il;
    }
}

public class ModernProgressBar : Control
{
    private int _value;
    private bool _marquee;
    private float _pos;
    private Timer _timer;

    public Color TrackColor { get; set; }
    public Color FillColor { get; set; }
    public Color OuterBackColor { get; set; }

    public int Value
    {
        get { return _value; }
        set { _value = Math.Max(0, Math.Min(100, value)); Invalidate(); }
    }

    public bool IsMarquee
    {
        get { return _marquee; }
        set
        {
            _marquee = value;
            if (_marquee) _timer.Start(); else _timer.Stop();
            Invalidate();
        }
    }

    public ModernProgressBar()
    {
        TrackColor = Color.FromArgb(226, 232, 240);
        FillColor = Color.FromArgb(0, 113, 227);
        OuterBackColor = Color.FromArgb(243, 245, 248);
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        _timer = new Timer { Interval = 30 };
        _timer.Tick += (s, e) =>
        {
            _pos += 0.035f;
            if (_pos > 1.35f) _pos = -0.35f;
            Invalidate();
        };
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && _timer != null) { _timer.Stop(); _timer.Dispose(); }
        base.Dispose(disposing);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (SolidBrush ob = new SolidBrush(OuterBackColor)) g.FillRectangle(ob, ClientRectangle);
        float r = Height / 2f;
        RectangleF track = new RectangleF(0, 0, Width - 0.5f, Height - 0.5f);
        using (GraphicsPath tp = UiKit.CreateRoundRect(track, r))
        using (SolidBrush tb = new SolidBrush(TrackColor))
        {
            g.FillPath(tb, tp);
            g.SetClip(tp);
            using (SolidBrush fb = new SolidBrush(FillColor))
            {
                if (_marquee)
                {
                    float bw = Math.Max(36f, Width * 0.32f);
                    float bx = _pos * Width;
                    using (GraphicsPath bp = UiKit.CreateRoundRect(new RectangleF(bx, 0, bw, Height), r))
                        g.FillPath(fb, bp);
                }
                else if (_value > 0)
                {
                    float bw = Math.Max(Height, Width * (_value / 100f));
                    using (GraphicsPath bp = UiKit.CreateRoundRect(new RectangleF(0, 0, bw, Height), r))
                        g.FillPath(fb, bp);
                }
            }
            g.ResetClip();
        }
    }
}

public class StatusPill : Control
{
    public Color DotColor { get; set; }
    public Color PillBack { get; set; }
    public Color PillBorder { get; set; }
    public Color OuterBackColor { get; set; }
    public bool ShowChevron { get; set; }
    private bool _hover;

    public StatusPill()
    {
        DotColor = Color.FromArgb(148, 163, 184);
        PillBack = Color.White;
        PillBorder = Color.FromArgb(226, 232, 240);
        OuterBackColor = Color.FromArgb(243, 245, 248);
        ForeColor = Color.FromArgb(51, 65, 85);
        ShowChevron = true;
        Cursor = Cursors.Hand;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (SolidBrush ob = new SolidBrush(OuterBackColor)) g.FillRectangle(ob, ClientRectangle);
        RectangleF rect = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (GraphicsPath path = UiKit.CreateRoundRect(rect, (Height - 1f) / 2f))
        using (SolidBrush bg = new SolidBrush(_hover ? Color.FromArgb(248, 250, 252) : PillBack))
        using (Pen pen = new Pen(_hover ? Color.FromArgb(148, 163, 184) : PillBorder, 1f))
        {
            g.FillPath(bg, path);
            g.DrawPath(pen, path);
        }
        int dotSize = Math.Max(7, (int)(Height * 0.28f));
        int dotX = 11;
        int dotY = (Height - dotSize) / 2;
        using (SolidBrush db = new SolidBrush(DotColor))
            g.FillEllipse(db, dotX, dotY, dotSize, dotSize);

        int rightPad = ShowChevron ? 26 : 12;
        Rectangle textRect = new Rectangle(dotX + dotSize + 7, 0, Math.Max(10, Width - (dotX + dotSize + 7 + rightPad)), Height);
        TextRenderer.DrawText(g, Text, Font, textRect, ForeColor,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);

        if (ShowChevron && Width > 60)
        {
            float cx = Width - 14f;
            float cy = Height / 2f;
            float s = Math.Max(3f, Height * 0.12f);
            using (Pen cp = new Pen(Color.FromArgb(100, 116, 139), 1.5f))
            {
                cp.StartCap = LineCap.Round;
                cp.EndCap = LineCap.Round;
                cp.LineJoin = LineJoin.Round;
                g.DrawLines(cp, new PointF[] {
                    new PointF(cx - s, cy - s * 0.45f),
                    new PointF(cx, cy + s * 0.55f),
                    new PointF(cx + s, cy - s * 0.45f)
                });
            }
        }
    }
}
'@
}

[UiKit]::EnableDpiAwareness()
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

# 单实例：已经有窗口在运行时，把旧窗口调到前台并退出本次启动
$Script:SingleInstanceMutex = $null
$createdNew = $false
$Script:SingleInstanceMutex = New-Object System.Threading.Mutex($true, 'Local\OldAppDownloader_SingleInstance', [ref]$createdNew)
if (-not $createdNew) {
    try {
        $old = Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq '旧版应用下载助手' } | Select-Object -First 1
        if ($old -and $old.MainWindowHandle -ne 0) {
            if ([UiKit]::IsIconic($old.MainWindowHandle)) { [UiKit]::ShowWindow($old.MainWindowHandle, 9) | Out-Null }
            [UiKit]::SetForegroundWindow($old.MainWindowHandle) | Out-Null
        } else {
            [System.Windows.Forms.MessageBox]::Show('旧版应用下载助手已经在运行。', '旧版应用下载助手') | Out-Null
        }
    } catch { }
    exit
}

$Script:DpiScale    = [UiKit]::GetDpiScale()
function S([int]$px) { return [int][Math]::Round($px * $Script:DpiScale) }

$Script:ScriptDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script:Ipatool      = Join-Path $Script:ScriptDir 'ipatool.exe'
$Script:StateHome    = Join-Path $Script:ScriptDir '.state'
$Script:AccountsRoot = Join-Path $Script:StateHome 'accounts'
$Script:AccountsFile = Join-Path $Script:StateHome 'accounts.json'
$Script:DownloadDir  = Join-Path $Script:ScriptDir '下载'
$Script:PassFile     = Join-Path $Script:StateHome 'passphrase.bin'
$Script:TmpDir       = Join-Path $Script:StateHome 'tmp'
$Script:CacheRoot    = Join-Path $Script:StateHome 'localappdata'
$Script:UA           = 'iTunes/12.6.5 (Windows; Microsoft Windows 10.0; x64) AppleWebKit/7604.500.1 (dt:2)'
$Script:Pass         = $null
$Script:CurrentApp   = $null
$Script:AllVersions  = @()
$Script:IsBusy       = $false
$Script:ActiveProc   = $null
$Script:CancelReq    = $false
$Script:LogExpanded  = $true
$Script:UseProxy     = $true
$Script:VersionWorkers = 2
$Script:ActiveProfileHome  = $null
$Script:SuppressRegionSave = $false
$Script:AccountStore = @{ ActiveId = ''; Accounts = @() }

# 颜色主题（浅色现代风 + Apple Blue 点缀）
$Script:Theme = @{
    Canvas      = [System.Drawing.Color]::FromArgb(243, 245, 248)
    Card        = [System.Drawing.Color]::White
    Border      = [System.Drawing.Color]::FromArgb(226, 232, 240)
    TextPrimary = [System.Drawing.Color]::FromArgb(15, 23, 42)
    TextMuted   = [System.Drawing.Color]::FromArgb(100, 116, 139)
    Accent      = [System.Drawing.Color]::FromArgb(0, 113, 227)
    Success     = [System.Drawing.Color]::FromArgb(16, 185, 129)
    Warning     = [System.Drawing.Color]::FromArgb(245, 158, 11)
    RowAlt      = [System.Drawing.Color]::FromArgb(248, 250, 252)
    LatestBg    = [System.Drawing.Color]::FromArgb(239, 246, 255)
    LatestFg    = [System.Drawing.Color]::FromArgb(29, 78, 216)
    LogBg       = [System.Drawing.Color]::FromArgb(24, 30, 39)
    LogBorder   = [System.Drawing.Color]::FromArgb(45, 55, 72)
    LogFg       = [System.Drawing.Color]::FromArgb(203, 213, 225)
    WarnBg      = [System.Drawing.Color]::FromArgb(255, 251, 235)
    WarnBorder  = [System.Drawing.Color]::FromArgb(253, 230, 138)
    WarnText    = [System.Drawing.Color]::FromArgb(146, 64, 14)
}

$Script:AppIconPath = Join-Path $Script:ScriptDir 'app.ico'
$Script:AppIcon = [UiKit]::CreateAppIconFromFile($Script:AppIconPath)

# 商店区域：Code 用于 iTunes Search/Lookup 的 country 参数；
# StoreFront 是 viewSoftware 页面接口的商店 ID，Suffix 是实测可用的平台后缀。
$Script:Regions = @(
    @{ Name = '中国大陆'; Code = 'cn'; StoreFront = '143465'; Suffix = '19,29' },
    @{ Name = '美国';     Code = 'us'; StoreFront = '143441'; Suffix = '19,29' },
    @{ Name = '中国香港'; Code = 'hk'; StoreFront = '143463'; Suffix = '2,29' },
    @{ Name = '中国台湾'; Code = 'tw'; StoreFront = '143470'; Suffix = '2,29' },
    @{ Name = '日本';     Code = 'jp'; StoreFront = '143462'; Suffix = '1,29' },
    @{ Name = '韩国';     Code = 'kr'; StoreFront = '143466'; Suffix = '2,29' },
    @{ Name = '新加坡';   Code = 'sg'; StoreFront = '143464'; Suffix = '19,29' },
    @{ Name = '英国';     Code = 'gb'; StoreFront = '143444'; Suffix = '2,29' },
    @{ Name = '德国';     Code = 'de'; StoreFront = '143443'; Suffix = '2,29' },
    @{ Name = '法国';     Code = 'fr'; StoreFront = '143442'; Suffix = '2,29' },
    @{ Name = '加拿大';   Code = 'ca'; StoreFront = '143455'; Suffix = '0,29' },
    @{ Name = '澳大利亚'; Code = 'au'; StoreFront = '143460'; Suffix = '2,29' }
)
$Script:Region = $Script:Regions[0]

New-Item -ItemType Directory -Force -Path $Script:StateHome    | Out-Null
New-Item -ItemType Directory -Force -Path $Script:AccountsRoot | Out-Null
New-Item -ItemType Directory -Force -Path $Script:DownloadDir  | Out-Null
New-Item -ItemType Directory -Force -Path $Script:TmpDir       | Out-Null
New-Item -ItemType Directory -Force -Path $Script:CacheRoot    | Out-Null
Get-ChildItem -LiteralPath $Script:TmpDir -Filter 'ipatool-macos-*' -Directory -ErrorAction SilentlyContinue |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

if (-not (Test-Path -LiteralPath $Script:Ipatool)) {
    [System.Windows.Forms.MessageBox]::Show("缺少 ipatool.exe，请把它放在：`n$Script:ScriptDir", '旧版应用下载助手') | Out-Null
    exit 1
}

if (-not ('IpaPlistTool' -as [type])) {
    Add-Type -Path (Join-Path $Script:ScriptDir 'IpaPlistTool.cs') -ReferencedAssemblies 'System.IO.Compression', 'System.IO.Compression.FileSystem'
}

# ---------------------------------------------------------------- 基础工具

function Get-KeychainPassphrase {
    if (Test-Path -LiteralPath $Script:PassFile) {
        try {
            $b = [System.IO.File]::ReadAllBytes($Script:PassFile)
            $p = [System.Security.Cryptography.ProtectedData]::Unprotect($b, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
            return [System.Text.Encoding]::UTF8.GetString($p)
        } catch {
            # 换机器/换用户后 DPAPI 解不开，重新生成（需要重新登录一次）
        }
    }
    $new = ([guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')).Substring(0, 32)
    $b = [System.Text.Encoding]::UTF8.GetBytes($new)
    $enc = [System.Security.Cryptography.ProtectedData]::Protect($b, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    [System.IO.File]::WriteAllBytes($Script:PassFile, $enc)
    return $new
}

function Get-SystemProxyUrl {
    try {
        $s = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($s.ProxyEnable -ne 1 -or -not $s.ProxyServer) { return $null }
        $srv = [string]$s.ProxyServer
        if ($srv -match '=') {
            foreach ($part in ($srv -split ';')) {
                if ($part -match '^(https?)=(.+)$') { $srv = $Matches[2]; if ($Matches[1] -eq 'https') { break } }
            }
        }
        if ($srv -notmatch '^https?://') { $srv = 'http://' + $srv }
        return $srv
    } catch { return $null }
}

function Quote-Arg([string]$a) {
    if ($a -match '[\s"]') { return '"' + ($a -replace '"', '\"') + '"' }
    return $a
}

function Format-Elapsed([TimeSpan]$ts) {
    if ($ts.TotalHours -ge 1) { return $ts.ToString('hh\:mm\:ss') }
    return $ts.ToString('mm\:ss')
}

function Format-Bytes([long]$bytes) {
    if ($bytes -le 0) { return '' }
    if ($bytes -ge 1GB) { return ('{0:N2} GB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N1} MB' -f ($bytes / 1MB)) }
    return ('{0:N0} KB' -f ($bytes / 1KB))
}

function Set-ProgressState {
    param(
        [bool]$Active = $false,
        [bool]$Marquee = $true,
        [int]$Value = 0,
        [bool]$Cancellable = $false
    )
    if ($null -eq $progBar) { return }
    $progBar.Visible = $Active
    $progBar.IsMarquee = ($Active -and $Marquee)
    if ($Active -and -not $Marquee) { $progBar.Value = $Value }
    if ($btnCancelOp) {
        $btnCancelOp.Visible = ($Active -and $Cancellable)
        $btnCancelOp.Enabled = ($Active -and $Cancellable)
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Invoke-Ipatool {
    param(
        [string[]]$Arguments,
        [string]$ProgressFile,
        [System.Windows.Forms.Label]$ProgressLabel,
        [string]$ProgressPrefix,
        [string[]]$ProgressDir,
        [bool]$Cancellable = $false,
        [string]$ProfileHome = ''
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Script:Ipatool
    $psi.Arguments = ($Arguments | ForEach-Object { Quote-Arg ([string]$_) }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $Script:ScriptDir
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    # 多账号隔离 HOME 目录（每个账号独立保存 .ipatool），共享 95 MB Apple 组件缓存（LOCALAPPDATA）
    $homeDir = if ($ProfileHome) { $ProfileHome } elseif ($Script:ActiveProfileHome) { $Script:ActiveProfileHome } else { $Script:StateHome }
    if (-not (Test-Path -LiteralPath $homeDir)) { New-Item -ItemType Directory -Force -Path $homeDir | Out-Null }
    $driveRoot = [System.IO.Path]::GetPathRoot($homeDir).TrimEnd('\')
    if ($driveRoot -match '^[A-Za-z]:$') {
        $psi.EnvironmentVariables['HOMEDRIVE'] = $driveRoot
        $psi.EnvironmentVariables['HOMEPATH'] = $homeDir.Substring(2)
    } else {
        $psi.EnvironmentVariables['USERPROFILE'] = $homeDir
    }
    $psi.EnvironmentVariables['TEMP'] = $Script:TmpDir
    $psi.EnvironmentVariables['TMP'] = $Script:TmpDir
    $psi.EnvironmentVariables['LOCALAPPDATA'] = $Script:CacheRoot
    $psi.EnvironmentVariables['IPATOOL_VERSION_NAME_WORKERS'] = [string]$Script:VersionWorkers
    if ($Script:UseProxy) {
        $proxy = Get-SystemProxyUrl
        if ($proxy) {
            $psi.EnvironmentVariables['HTTP_PROXY'] = $proxy
            $psi.EnvironmentVariables['HTTPS_PROXY'] = $proxy
            $psi.EnvironmentVariables['ALL_PROXY'] = $proxy
        }
    }

    $Script:CancelReq = $false
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = [System.Diagnostics.Process]::Start($psi)
    $Script:ActiveProc = $p
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()

    $showBar = [bool]($ProgressPrefix -or $ProgressFile -or $ProgressDir)
    if ($showBar) { Set-ProgressState -Active $true -Marquee $true -Cancellable $Cancellable }

    $lastBytes = [long]0
    $lastMs = [double]0
    $speedMBs = [double]0

    try {
        while (-not $p.WaitForExit(150)) {
            [System.Windows.Forms.Application]::DoEvents()
            if ($Script:CancelReq) {
                try { if (-not $p.HasExited) { $p.Kill() } } catch { }
                try { $p.WaitForExit(1500) | Out-Null } catch { }
                if ($ProgressFile -and (Test-Path -LiteralPath $ProgressFile)) {
                    try { Remove-Item -LiteralPath $ProgressFile -Force -ErrorAction SilentlyContinue } catch { }
                }
                return [pscustomobject]@{ ExitCode = -1; Cancelled = $true; Out = ''; Err = '操作已取消'; All = '' }
            }
            if ($ProgressFile -and $ProgressLabel) {
                try {
                    $len = (Get-Item -LiteralPath $ProgressFile -ErrorAction Stop).Length
                    $nowMs = $sw.Elapsed.TotalMilliseconds
                    $dt = ($nowMs - $lastMs) / 1000.0
                    if ($dt -ge 0.45) {
                        $delta = [Math]::Max(0, $len - $lastBytes)
                        $inst = ($delta / 1MB) / $dt
                        if ($speedMBs -le 0) { $speedMBs = $inst } else { $speedMBs = $speedMBs * 0.65 + $inst * 0.35 }
                        $lastBytes = $len
                        $lastMs = $nowMs
                    }
                    $speedTxt = if ($speedMBs -gt 0.05) { (' · {0:N1} MB/s' -f $speedMBs) } else { '' }
                    $ProgressLabel.Text = ('{0}… {1:N1} MB{2} · {3}' -f $ProgressPrefix, ($len / 1MB), $speedTxt, (Format-Elapsed $sw.Elapsed))
                } catch { }
            }
            if ($ProgressDir -and $ProgressLabel) {
                $sum = 0
                foreach ($d in $ProgressDir) {
                    if (Test-Path -LiteralPath $d) {
                        try { $sum += [long]((Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) } catch { }
                    }
                }
                if ($sum -gt 0) {
                    $ProgressLabel.Text = ('{0}… 已缓存 {1:N0} MB · {2}' -f $ProgressPrefix, ($sum / 1MB), (Format-Elapsed $sw.Elapsed))
                }
            }
            if ($ProgressPrefix -and $ProgressLabel -and -not $ProgressFile -and -not $ProgressDir) {
                $ProgressLabel.Text = ('{0}… {1}' -f $ProgressPrefix, (Format-Elapsed $sw.Elapsed))
            }
        }
        $p.WaitForExit()
        $out = $outTask.Result
        $err = $errTask.Result
        return [pscustomobject]@{ ExitCode = $p.ExitCode; Cancelled = $false; Out = $out; Err = $err; All = ($out + "`n" + $err) }
    } finally {
        $Script:ActiveProc = $null
        if ($showBar) { Set-ProgressState -Active $false }
    }
}

function Get-IpatoolJson([string]$text) {
    $lines = $text -split "`r?`n"
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $l = $lines[$i].Trim()
        if ($l.StartsWith('{')) {
            try { return ($l | ConvertFrom-Json) } catch { }
        }
    }
    return $null
}

function Get-IpatoolError($res) {
    if ($res.Cancelled) { return '已由用户取消' }
    $j = Get-IpatoolJson $res.All
    if ($j) {
        if ($j.error) { return [string]$j.error }
        if ($j.message) { return [string]$j.message }
    }
    $txt = ($res.Err + "`n" + $res.Out).Trim()
    if ($txt.Length -gt 600) { $txt = $txt.Substring(0, 600) + '…' }
    return $txt
}

function Log([string]$m) {
    if ($null -eq $txtLog) { return }
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m
    $txtLog.AppendText($line + "`r`n")
    $txtLog.SelectionStart = $txtLog.TextLength
    $txtLog.ScrollToCaret()
}

function Get-RegionByCode([string]$Code) {
    foreach ($rg in $Script:Regions) {
        if ($rg.Code -eq $Code) { return $rg }
    }
    return $Script:Regions[0]
}

function Select-RegionByCode {
    param([string]$Code, [bool]$Silent = $false)
    for ($i = 0; $i -lt $Script:Regions.Count; $i++) {
        if ($Script:Regions[$i].Code -eq $Code) {
            $Script:SuppressRegionSave = $true
            try {
                if ($cboRegion -and $cboRegion.SelectedIndex -ne $i) { $cboRegion.SelectedIndex = $i }
                $Script:Region = $Script:Regions[$i]
            } finally {
                $Script:SuppressRegionSave = $false
            }
            if (-not $Silent) { Log "商店区域已联动切换为：$($Script:Region.Name)（$($Script:Region.Code)）" }
            return
        }
    }
}

function Get-AccountProfileDir([string]$AccountId) {
    return (Join-Path $Script:AccountsRoot $AccountId)
}

function Get-ActiveAccount {
    if (-not $Script:AccountStore.ActiveId) { return $null }
    foreach ($a in @($Script:AccountStore.Accounts)) {
        if ($a.id -eq $Script:AccountStore.ActiveId) { return $a }
    }
    return $null
}

function Save-AccountStore {
    try {
        $payload = @{
            activeId = [string]$Script:AccountStore.ActiveId
            accounts = @($Script:AccountStore.Accounts | ForEach-Object {
                @{
                    id         = [string]$_.id
                    email      = [string]$_.email
                    regionCode = [string]$_.regionCode
                }
            })
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($Script:AccountsFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        Log "保存账号列表失败：$($_.Exception.Message)"
    }
}

function Load-AccountStore {
    $Script:AccountStore = @{ ActiveId = ''; Accounts = @() }
    if (-not (Test-Path -LiteralPath $Script:AccountsFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($Script:AccountsFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $list = @()
        foreach ($item in @($raw.accounts)) {
            if ($item -and $item.id -and $item.email) {
                $rc = if ($item.regionCode) { [string]$item.regionCode } else { 'cn' }
                $list += [pscustomobject]@{
                    id         = [string]$item.id
                    email      = [string]$item.email
                    regionCode = $rc
                }
            }
        }
        $Script:AccountStore.Accounts = @($list)
        $Script:AccountStore.ActiveId = if ($raw.activeId) { [string]$raw.activeId } else { '' }
    } catch {
        Log "读取账号配置失败：$($_.Exception.Message)"
    }
}

function Update-AccountBadge {
    param([string]$Email = '', [string]$RegionCode = '', [bool]$Expired = $false)
    if (-not $pillAccount) { return }
    $cnt = @($Script:AccountStore.Accounts).Count
    if ($Email) {
        $rg = if ($RegionCode) { Get-RegionByCode $RegionCode } else { $Script:Region }
        if ($Expired) {
            $pillAccount.DotColor = $Script:Theme.Warning
            $pillAccount.Text = "已过期：$Email"
            $toolTip.SetToolTip($pillAccount, "账号 $Email 登录态已过期，点击可重新登录或切换其他账号")
        } else {
            $pillAccount.DotColor = $Script:Theme.Success
            $pillAccount.Text = "$Email  [$($rg.Name)]"
            $extra = if ($cnt -gt 1) { "（已保存 $cnt 个账号，点击下拉秒切）" } else { '（点击可添加或管理多个账号）' }
            $toolTip.SetToolTip($pillAccount, "当前账号：$Email · 绑定区域：$($rg.Name)$extra")
        }
    } else {
        $pillAccount.DotColor = $Script:Theme.Warning
        $pillAccount.Text = '未登录 Apple ID'
        $toolTip.SetToolTip($pillAccount, '点击登录或添加 Apple ID')
    }
    if ($btnLogin) {
        if ($cnt -gt 1) { $btnLogin.Text = "账号管理 ($cnt)" }
        elseif ($cnt -eq 1) { $btnLogin.Text = '账号管理' }
        else { $btnLogin.Text = '登录 Apple ID' }
    }
    $pillAccount.Invalidate()
}

function Set-Busy([bool]$busy) {
    $Script:IsBusy = $busy
    foreach ($c in @($btnQuery, $btnDownload, $btnLogin, $btnClearLogin, $btnDownloaded, $cboRegion, $cboWorkers)) {
        if ($c) { $c.Enabled = -not $busy }
    }
    if ($btnITunes) { $btnITunes.Enabled = (-not $busy) -and ($null -ne $Script:CurrentApp) }
    if ($btnRefreshVer) { $btnRefreshVer.Enabled = (-not $busy) -and ($null -ne $Script:CurrentApp) }
    [System.Windows.Forms.Application]::DoEvents()
}

# ---------------------------------------------------------------- 多账号管理

function Test-Account {
    param([string]$ProfileHome = '')
    $res = Invoke-Ipatool -Arguments @('auth', 'info', '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProfileHome $ProfileHome
    $j = Get-IpatoolJson $res.All
    if ($j -and $j.success) { return $j }
    return $null
}

function Invoke-Login {
    param([string]$Email, [string]$Password, [string]$AuthCode, [string]$ProfileHome = '')
    $a = @('auth', 'login', '-e', $Email, '-p', $Password, '--keychain-passphrase', $Script:Pass, '--non-interactive', '--format', 'json')
    if ($AuthCode) { $a += @('--auth-code', $AuthCode) }
    Log "正在登录 Apple ID：$Email（首次会按需读取 Apple 系统组件，多账号共用缓存）…"
    if ($lblStatus) { $lblStatus.Text = "登录 $Email 中…" }
    $res = Invoke-Ipatool -Arguments $a -ProgressLabel $lblStatus -ProgressPrefix '登录中' -ProgressDir @($Script:TmpDir, (Join-Path $Script:CacheRoot 'ipatool')) -Cancellable $true -ProfileHome $ProfileHome
    if ($lblStatus) { $lblStatus.Text = '就绪' }
    if ($res.Cancelled) { return @{ Ok = $false; Message = '登录已取消' } }
    try {
        $line = '[{0}] email={1} authCode={2} result={3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Email, $(if ($AuthCode) { 'yes' } else { 'no' }), (($res.All -replace '\s+', ' ').Trim())
        Add-Content -LiteralPath (Join-Path $Script:StateHome 'login.log') -Value $line -Encoding UTF8
    } catch { }
    $j = Get-IpatoolJson $res.All
    if ($j -and $j.success) { return @{ Ok = $true } }
    if ($res.All -match '2FA code is required') { return @{ Ok = $false; Need2FA = $true; Message = '需要双重认证验证码' } }
    return @{ Ok = $false; Message = (Get-IpatoolError $res) }
}

function Initialize-Accounts {
    Load-AccountStore
    $legacyDir = Join-Path $Script:StateHome '.ipatool'
    # 兼容旧版：首次升级时把原 .state\.ipatool 自动迁移成第一个多账号配置（免重新登录）
    if ((@($Script:AccountStore.Accounts).Count -eq 0) -and (Test-Path -LiteralPath (Join-Path $legacyDir 'account'))) {
        $j = Test-Account -ProfileHome $Script:StateHome
        if ($j -and $j.email) {
            $id = 'acc_default'
            $targetProfile = Get-AccountProfileDir $id
            New-Item -ItemType Directory -Force -Path $targetProfile | Out-Null
            $destIpatool = Join-Path $targetProfile '.ipatool'
            if (-not (Test-Path -LiteralPath $destIpatool)) {
                Move-Item -LiteralPath $legacyDir -Destination $destIpatool -Force
            }
            $Script:AccountStore.Accounts = @(
                [pscustomobject]@{ id = $id; email = [string]$j.email; regionCode = $Script:Region.Code }
            )
            $Script:AccountStore.ActiveId = $id
            Save-AccountStore
            Log "已自动迁移现有账号至多账号管理：$($j.email)（无需重新登录）"
        }
    }

    $active = Get-ActiveAccount
    if (-not $active -and @($Script:AccountStore.Accounts).Count -gt 0) {
        $active = $Script:AccountStore.Accounts[0]
        $Script:AccountStore.ActiveId = $active.id
        Save-AccountStore
    }

    if ($active) {
        $Script:ActiveProfileHome = Get-AccountProfileDir $active.id
        Select-RegionByCode -Code $active.regionCode -Silent $true
        $j = Test-Account -ProfileHome $Script:ActiveProfileHome
        if ($j) {
            Update-AccountBadge -Email $active.email -RegionCode $active.regionCode -Expired $false
            $rg = Get-RegionByCode $active.regionCode
            Log "当前账号：$($active.email)（绑定区域：$($rg.Name)，共保存 $(@($Script:AccountStore.Accounts).Count) 个账号）"
        } else {
            Update-AccountBadge -Email $active.email -RegionCode $active.regionCode -Expired $true
            Log "当前账号 $($active.email) 的登录态可能已过期，查询时将提示重登。"
        }
    } else {
        $Script:ActiveProfileHome = $null
        Update-AccountBadge -Email ''
        Log '尚未登录，首次查询会弹出登录窗口（支持添加多个不同区域的 Apple ID 免退出秒切）。'
    }
}

function Switch-ToAccount {
    param([string]$AccountId, [bool]$PromptIfExpired = $true)
    $target = $null
    foreach ($a in @($Script:AccountStore.Accounts)) {
        if ($a.id -eq $AccountId) { $target = $a; break }
    }
    if (-not $target) { return $false }

    $Script:AccountStore.ActiveId = $target.id
    $Script:ActiveProfileHome = Get-AccountProfileDir $target.id
    Save-AccountStore
    Select-RegionByCode -Code $target.regionCode -Silent $true

    $rg = Get-RegionByCode $target.regionCode
    $j = Test-Account -ProfileHome $Script:ActiveProfileHome
    if ($j) {
        Update-AccountBadge -Email $target.email -RegionCode $target.regionCode -Expired $false
        Log "已切换账号：$($target.email)（自动联动区域：$($rg.Name) $($rg.Code)，无需重新登录）"
        $lblStatus.Text = "已切换至 $($target.email) [$($rg.Name)]"
        return $true
    }
    Update-AccountBadge -Email $target.email -RegionCode $target.regionCode -Expired $true
    Log "账号 $($target.email) 登录态已过期，需要重新验证。"
    if ($PromptIfExpired) {
        $ans = [System.Windows.Forms.MessageBox]::Show("账号 $($target.email) 的登录态已过期，是否立即重新登录？`n（不会影响其他已保存账号）", '重新登录', 'YesNo', 'Question')
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
            return (Show-LoginDialog -PrefillEmail $target.email -DefaultRegionCode $target.regionCode -TargetAccountId $target.id -DialogTitle '重新登录 Apple ID')
        }
    }
    return $false
}

function Show-LoginDialog {
    param(
        [string]$PrefillEmail = '',
        [string]$DefaultRegionCode = '',
        [string]$TargetAccountId = '',
        [string]$DialogTitle = '添加 / 登录 Apple ID'
    )
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $DialogTitle
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $dlg.ClientSize = New-Object System.Drawing.Size((S 468), (S 372))
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.BackColor = $Script:Theme.Canvas
    $dlg.Font = $form.Font
    $dlg.Icon = $Script:AppIcon
    $dlg.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($dlg.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

    $card = New-Object ModernCardPanel
    $card.Location = New-Object System.Drawing.Point((S 16), (S 16))
    $card.Size = New-Object System.Drawing.Size((S 436), (S 290))
    $card.OuterBackColor = $Script:Theme.Canvas
    $dlg.Controls.Add($card)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = if ($TargetAccountId) { '重新验证该 Apple ID（不影响其他已保存账号）' } else { '登录 Apple ID（支持保存多个账号，之后免退出秒切）' }
    $lblTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.8, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = $Script:Theme.TextPrimary
    $lblTitle.Location = New-Object System.Drawing.Point((S 18), (S 14))
    $lblTitle.AutoSize = $true
    $card.Controls.Add($lblTitle)

    $mkRow = {
        param($labelText, $y, $isPwd, $cue, $rightPad)
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $labelText
        $l.ForeColor = $Script:Theme.TextPrimary
        $l.Location = New-Object System.Drawing.Point((S 18), (S ($y + 7)))
        $l.AutoSize = $true
        $card.Controls.Add($l)

        $hostPnl = New-Object ModernInputHost
        $hostPnl.Location = New-Object System.Drawing.Point((S 128), (S $y))
        $hostPnl.Size = New-Object System.Drawing.Size((S (290 - $rightPad)), (S 32))
        $tb = New-Object System.Windows.Forms.TextBox
        $tb.Font = $form.Font
        $tb.ForeColor = $Script:Theme.TextPrimary
        if ($isPwd) { $tb.UseSystemPasswordChar = $true }
        $hostPnl.AttachTextBox($tb)
        if ($cue) { $tb.Add_HandleCreated({ [UiKit]::SetCueBanner($this, $cue) }.GetNewClosure()) }
        $card.Controls.Add($hostPnl)
        return $tb
    }

    $tbEmail = & $mkRow 'Apple ID' 48 $false '邮箱或手机号' 0
    if ($PrefillEmail) { $tbEmail.Text = $PrefillEmail }

    $tbPass = & $mkRow '密码' 88 $true '请输入密码' 58
    $btnShowPwd = New-Object ModernButton
    $btnShowPwd.Text = '显示'
    $btnShowPwd.Location = New-Object System.Drawing.Point((S 366), (S 88))
    $btnShowPwd.Size = New-Object System.Drawing.Size((S 52), (S 32))
    $btnShowPwd.ApplyPreset('secondary', [System.Drawing.Color]::White)
    $btnShowPwd.Add_Click({
        $tbPass.UseSystemPasswordChar = -not $tbPass.UseSystemPasswordChar
        $btnShowPwd.Text = if ($tbPass.UseSystemPasswordChar) { '显示' } else { '隐藏' }
    })
    $card.Controls.Add($btnShowPwd)

    $tbCode = & $mkRow '2FA 验证码' 128 $false '可选，6 位数字（留空将自动弹窗）' 0
    $tbCode.MaxLength = 6
    $tbCode.Add_KeyPress({ param($s, $e) if ($e.KeyChar -notmatch '[0-9]' -and -not [char]::IsControl($e.KeyChar)) { $e.Handled = $true } })

    $lblBindReg = New-Object System.Windows.Forms.Label
    $lblBindReg.Text = '所属商店区域'
    $lblBindReg.ForeColor = $Script:Theme.TextPrimary
    $lblBindReg.Location = New-Object System.Drawing.Point((S 18), (S 174))
    $lblBindReg.AutoSize = $true
    $card.Controls.Add($lblBindReg)

    $cboBindReg = New-Object System.Windows.Forms.ComboBox
    $cboBindReg.DropDownStyle = 'DropDownList'
    $cboBindReg.FlatStyle = 'Flat'
    $cboBindReg.BackColor = [System.Drawing.Color]::White
    $cboBindReg.Location = New-Object System.Drawing.Point((S 128), (S 170))
    $cboBindReg.Size = New-Object System.Drawing.Size((S 290), (S 28))
    $defCode = if ($DefaultRegionCode) { $DefaultRegionCode } else { $Script:Region.Code }
    $defIdx = 0
    for ($i = 0; $i -lt $Script:Regions.Count; $i++) {
        [void]$cboBindReg.Items.Add("$($Script:Regions[$i].Name) ($($Script:Regions[$i].Code))")
        if ($Script:Regions[$i].Code -eq $defCode) { $defIdx = $i }
    }
    $cboBindReg.SelectedIndex = $defIdx
    $card.Controls.Add($cboBindReg)

    $warnCard = New-Object ModernCardPanel
    $warnCard.Location = New-Object System.Drawing.Point((S 18), (S 210))
    $warnCard.Size = New-Object System.Drawing.Size((S 400), (S 66))
    $warnCard.Radius = 7
    $warnCard.FillColor = $Script:Theme.WarnBg
    $warnCard.BorderColor = $Script:Theme.WarnBorder
    $warnCard.OuterBackColor = [System.Drawing.Color]::White
    $card.Controls.Add($warnCard)

    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Text = "· 密码仅用于本次登录且不保存；连续输错可能触发 Apple 安全锁定。`r`n· 多个账号共用同一份 95 MB Apple 组件缓存，添加新号无需重复下载。"
    $lblHint.ForeColor = $Script:Theme.WarnText
    $lblHint.BackColor = $Script:Theme.WarnBg
    $lblHint.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.3)
    $lblHint.Location = New-Object System.Drawing.Point((S 10), (S 10))
    $lblHint.Size = New-Object System.Drawing.Size((S 380), (S 48))
    $warnCard.Controls.Add($lblHint)

    $btnOk = New-Object ModernButton
    $btnOk.Text = '登录'
    $btnOk.Location = New-Object System.Drawing.Point((S 256), (S 320))
    $btnOk.Size = New-Object System.Drawing.Size((S 94), (S 34))
    $btnOk.ApplyPreset('primary', $Script:Theme.Canvas)
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK

    $btnCancel = New-Object ModernButton
    $btnCancel.Text = '取消'
    $btnCancel.Location = New-Object System.Drawing.Point((S 358), (S 320))
    $btnCancel.Size = New-Object System.Drawing.Size((S 94), (S 34))
    $btnCancel.ApplyPreset('secondary', $Script:Theme.Canvas)
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

    $dlg.Controls.Add($btnOk); $dlg.Controls.Add($btnCancel)
    $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCancel

    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return $false }

    $email = $tbEmail.Text.Trim(); $pwd = $tbPass.Text; $code = $tbCode.Text.Trim()
    $chosenRegion = $Script:Regions[$cboBindReg.SelectedIndex].Code
    if (-not $email -or -not $pwd) {
        [System.Windows.Forms.MessageBox]::Show('请填写 Apple ID 和密码。', '登录', 'OK', 'Information') | Out-Null
        return $false
    }

    # 若指定了目标 ID 或已有相同邮箱，原地复用其目录；否则新建隔离目录（失败时自动清理，不破坏旧账号）
    $existing = $null
    if ($TargetAccountId) {
        foreach ($a in @($Script:AccountStore.Accounts)) { if ($a.id -eq $TargetAccountId) { $existing = $a; break } }
    }
    if (-not $existing) {
        foreach ($a in @($Script:AccountStore.Accounts)) {
            if ([string]::Equals($a.email, $email, [StringComparison]::OrdinalIgnoreCase)) { $existing = $a; break }
        }
    }
    $isNew = ($null -eq $existing)
    $accId = if ($existing) { $existing.id } else { 'acc_' + ([guid]::NewGuid().ToString('N').Substring(0, 8)) }
    $targetHome = Get-AccountProfileDir $accId
    New-Item -ItemType Directory -Force -Path $targetHome | Out-Null

    $r = Invoke-Login -Email $email -Password $pwd -AuthCode $code -ProfileHome $targetHome
    if ($r.Need2FA -and -not $code) {
        $code = Show-2FADialog
        if ($code) { $r = Invoke-Login -Email $email -Password $pwd -AuthCode $code -ProfileHome $targetHome }
    }
    if ($r.Ok) {
        if ($isNew) {
            $Script:AccountStore.Accounts = @($Script:AccountStore.Accounts) + @([pscustomobject]@{
                id         = $accId
                email      = $email
                regionCode = $chosenRegion
            })
        } else {
            $existing.email = $email
            $existing.regionCode = $chosenRegion
        }
        $Script:AccountStore.ActiveId = $accId
        $Script:ActiveProfileHome = $targetHome
        Save-AccountStore
        Select-RegionByCode -Code $chosenRegion -Silent $true
        Update-AccountBadge -Email $email -RegionCode $chosenRegion -Expired $false
        $rg = Get-RegionByCode $chosenRegion
        Log "登录成功：$email（已保存并切换，绑定区域：$($rg.Name)）"
        return $true
    }
    if ($isNew -and (Test-Path -LiteralPath $targetHome)) {
        Remove-Item -LiteralPath $targetHome -Recurse -Force -ErrorAction SilentlyContinue
    }
    [System.Windows.Forms.MessageBox]::Show("登录失败：`n$($r.Message)`n`n注意：连续输错密码会被 Apple 安全封禁，请确认账号和密码后再试。", '登录', 'OK', 'Warning') | Out-Null
    return $false
}

function Show-2FADialog {
    $d = New-Object System.Windows.Forms.Form
    $d.Text = '双重认证'
    $d.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $d.ClientSize = New-Object System.Drawing.Size((S 380), (S 196))
    $d.StartPosition = 'CenterParent'
    $d.FormBorderStyle = 'FixedDialog'
    $d.MaximizeBox = $false
    $d.MinimizeBox = $false
    $d.BackColor = $Script:Theme.Canvas
    $d.Font = $form.Font
    $d.Icon = $Script:AppIcon
    $d.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($d.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

    $card = New-Object ModernCardPanel
    $card.Location = New-Object System.Drawing.Point((S 16), (S 16))
    $card.Size = New-Object System.Drawing.Size((S 348), (S 116))
    $card.OuterBackColor = $Script:Theme.Canvas
    $d.Controls.Add($card)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = '请输入发送到受信任设备的 6 位验证码'
    $lbl.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $lbl.ForeColor = $Script:Theme.TextPrimary
    $lbl.Location = New-Object System.Drawing.Point((S 18), (S 16))
    $lbl.AutoSize = $true
    $card.Controls.Add($lbl)

    $tbHost = New-Object ModernInputHost
    $tbHost.Location = New-Object System.Drawing.Point((S 18), (S 50))
    $tbHost.Size = New-Object System.Drawing.Size((S 312), (S 44))
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Font = New-Object System.Drawing.Font('Consolas', 17, [System.Drawing.FontStyle]::Bold)
    $tb.ForeColor = $Script:Theme.TextPrimary
    $tb.MaxLength = 6
    $tb.TextAlign = 'Center'
    $tb.Add_KeyPress({ param($s, $e) if ($e.KeyChar -notmatch '[0-9]' -and -not [char]::IsControl($e.KeyChar)) { $e.Handled = $true } })
    $tbHost.AttachTextBox($tb)
    $card.Controls.Add($tbHost)

    $ok = New-Object ModernButton
    $ok.Text = '验证'
    $ok.Location = New-Object System.Drawing.Point((S 180), (S 146))
    $ok.Size = New-Object System.Drawing.Size((S 88), (S 34))
    $ok.ApplyPreset('primary', $Script:Theme.Canvas)
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK

    $cancel = New-Object ModernButton
    $cancel.Text = '取消'
    $cancel.Location = New-Object System.Drawing.Point((S 276), (S 146))
    $cancel.Size = New-Object System.Drawing.Size((S 88), (S 34))
    $cancel.ApplyPreset('secondary', $Script:Theme.Canvas)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

    $d.Controls.Add($ok); $d.Controls.Add($cancel)
    $d.AcceptButton = $ok; $d.CancelButton = $cancel
    $d.Add_Shown({ $tb.Focus() })

    if ($d.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return '' }
    return $tb.Text.Trim()
}

function Ensure-Account {
    $active = Get-ActiveAccount
    if ($active) {
        $Script:ActiveProfileHome = Get-AccountProfileDir $active.id
        $j = Test-Account -ProfileHome $Script:ActiveProfileHome
        if ($j) {
            Update-AccountBadge -Email $active.email -RegionCode $active.regionCode -Expired $false
            return $true
        }
        Update-AccountBadge -Email $active.email -RegionCode $active.regionCode -Expired $true
        return (Show-LoginDialog -PrefillEmail $active.email -DefaultRegionCode $active.regionCode -TargetAccountId $active.id -DialogTitle '登录态已过期，请重新登录')
    }
    Update-AccountBadge -Email ''
    return (Show-LoginDialog)
}

function Remove-SingleAccount([string]$AccountId) {
    $target = $null
    foreach ($a in @($Script:AccountStore.Accounts)) { if ($a.id -eq $AccountId) { $target = $a; break } }
    if (-not $target) { return }
    $pdir = Get-AccountProfileDir $target.id
    try { $null = Invoke-Ipatool -Arguments @('auth', 'revoke', '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProfileHome $pdir } catch { }
    if (Test-Path -LiteralPath $pdir) { Remove-Item -LiteralPath $pdir -Recurse -Force -ErrorAction SilentlyContinue }
    $Script:AccountStore.Accounts = @($Script:AccountStore.Accounts | Where-Object { $_.id -ne $AccountId })
    if ($Script:AccountStore.ActiveId -eq $AccountId) {
        if (@($Script:AccountStore.Accounts).Count -gt 0) {
            $next = $Script:AccountStore.Accounts[0]
            $Script:AccountStore.ActiveId = $next.id
            $Script:ActiveProfileHome = Get-AccountProfileDir $next.id
            Save-AccountStore
            [void](Switch-ToAccount -AccountId $next.id -PromptIfExpired $false)
        } else {
            $Script:AccountStore.ActiveId = ''
            $Script:ActiveProfileHome = $null
            Save-AccountStore
            Update-AccountBadge -Email ''
        }
    } else {
        Save-AccountStore
        $cur = Get-ActiveAccount
        if ($cur) { Update-AccountBadge -Email $cur.email -RegionCode $cur.regionCode }
    }
    Log "已移除账号：$($target.email)"
}

function Reset-AllAccountStates {
    foreach ($a in @($Script:AccountStore.Accounts)) {
        $pdir = Get-AccountProfileDir $a.id
        try { $null = Invoke-Ipatool -Arguments @('auth', 'revoke', '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProfileHome $pdir } catch { }
    }
    foreach ($p in @($Script:AccountsRoot, (Join-Path $Script:StateHome '.ipatool'), (Join-Path $Script:CacheRoot 'ipatool'))) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    foreach ($f in @($Script:AccountsFile, $Script:PassFile)) {
        if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    }
    New-Item -ItemType Directory -Force -Path $Script:AccountsRoot | Out-Null
    $Script:AccountStore = @{ ActiveId = ''; Accounts = @() }
    $Script:ActiveProfileHome = $null
    $Script:Pass = Get-KeychainPassphrase
}

function Clear-LoginInfo {
    $cnt = @($Script:AccountStore.Accounts).Count
    $cntTip = if ($cnt -gt 0) { "（当前共保存 $cnt 个 Apple ID）" } else { '' }
    $ans = [System.Windows.Forms.MessageBox]::Show("将退出并删除本机保存的全部账号登录信息$cntTip（包括 cookies、密钥与组件缓存）。`n`n提示：如果只想删除单个账号，请点「账号管理」操作。`n注意：下载目录里的 IPA 不会被删除；发送给别人前请用「已下载 IPA 处理…」→「清除账号信息」。`n`n继续清空全部？", '清除全部登录信息', 'YesNo', 'Warning')
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Reset-AllAccountStates
    Get-ChildItem -LiteralPath $Script:StateHome -Filter 'versions-*.json' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Update-AccountBadge -Email ''
    Log '已清除本机全部账号登录信息（cookies / 密钥 / 缓存）。'
    [System.Windows.Forms.MessageBox]::Show('已清除本机全部登录信息。', '清除登录信息', 'OK', 'Information') | Out-Null
}

function Show-AccountQuickMenu {
    if ($Script:IsBusy) { return }
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.Font = $form.Font

    $list = @($Script:AccountStore.Accounts)
    if ($list.Count -gt 0) {
        foreach ($acc in $list) {
            $rg = Get-RegionByCode $acc.regionCode
            $isCur = ($acc.id -eq $Script:AccountStore.ActiveId)
            $prefix = if ($isCur) { '✓  ' } else { '     ' }
            $mi = $menu.Items.Add("$prefix$($acc.email)   [$($rg.Name)]")
            if ($isCur) { $mi.Font = New-Object System.Drawing.Font($form.Font, [System.Drawing.FontStyle]::Bold) }
            $targetId = $acc.id
            $mi.Add_Click({
                if ($targetId -ne $Script:AccountStore.ActiveId) {
                    [void](Switch-ToAccount -AccountId $targetId)
                }
            }.GetNewClosure())
        }
        [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    }

    $miAdd = $menu.Items.Add('＋  添加新 Apple ID…')
    $miAdd.Add_Click({ [void](Show-LoginDialog -DialogTitle '添加新 Apple ID') })

    $curAcc = Get-ActiveAccount
    if ($curAcc) {
        $miRelogin = $menu.Items.Add('↻  重新登录当前账号…')
        $miRelogin.Add_Click({
            $c = Get-ActiveAccount
            if ($c) { [void](Show-LoginDialog -PrefillEmail $c.email -DefaultRegionCode $c.regionCode -TargetAccountId $c.id -DialogTitle '重新登录当前账号') }
        })
    }

    $miMgr = $menu.Items.Add('⚙  多账号管理…')
    $miMgr.Add_Click({ Show-AccountsDialog })

    $pt = $pillAccount.PointToScreen((New-Object System.Drawing.Point(0, ($pillAccount.Height + 2))))
    $menu.Show($pt)
}

function Show-AccountsDialog {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '多账号管理（免退出秒切）'
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $dlg.ClientSize = New-Object System.Drawing.Size((S 680), (S 430))
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 620), (S 360))
    $dlg.StartPosition = 'CenterParent'
    $dlg.BackColor = $Script:Theme.Canvas
    $dlg.Font = $form.Font
    $dlg.Icon = $Script:AppIcon
    $dlg.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($dlg.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

    $lblTip = New-Object System.Windows.Forms.Label
    $lblTip.Text = '每个 Apple ID 独立保存登录态且共用 95 MB 系统组件缓存，双击或点击「切换使用」即可免重登秒切'
    $lblTip.ForeColor = $Script:Theme.TextMuted
    $lblTip.Location = New-Object System.Drawing.Point((S 16), (S 14))
    $lblTip.Size = New-Object System.Drawing.Size((S 648), (S 20))
    $lblTip.Anchor = 'Top,Left,Right'
    $lblTip.AutoEllipsis = $true
    $dlg.Controls.Add($lblTip)

    $card = New-Object ModernCardPanel
    $card.Location = New-Object System.Drawing.Point((S 16), (S 40))
    $card.Size = New-Object System.Drawing.Size((S 648), (S 318))
    $card.Anchor = 'Top,Bottom,Left,Right'
    $card.OuterBackColor = $Script:Theme.Canvas
    $dlg.Controls.Add($card)

    $lv = New-Object ModernListView
    $lv.Location = New-Object System.Drawing.Point((S 10), (S 10))
    $lv.Size = New-Object System.Drawing.Size((S 628), (S 298))
    $lv.Anchor = 'Top,Bottom,Left,Right'
    $lv.View = [System.Windows.Forms.View]::Details
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.SetRowHeight((S 30))
    [void]$lv.Columns.Add('状态', (S 96))
    [void]$lv.Columns.Add('Apple ID', (S 340))
    [void]$lv.Columns.Add('绑定商店区域', (S 170))
    $card.Controls.Add($lv)

    $refreshAccList = {
        $lv.BeginUpdate()
        try {
            $lv.Items.Clear()
            $i = 0
            foreach ($acc in @($Script:AccountStore.Accounts)) {
                $isCur = ($acc.id -eq $Script:AccountStore.ActiveId)
                $rg = Get-RegionByCode $acc.regionCode
                $it = New-Object System.Windows.Forms.ListViewItem($(if ($isCur) { '● 当前使用' } else { '已保存' }))
                [void]$it.SubItems.Add($acc.email)
                [void]$it.SubItems.Add("$($rg.Name) ($($rg.Code))")
                $it.Tag = $acc
                if ($isCur) {
                    $it.BackColor = $Script:Theme.LatestBg
                    $it.ForeColor = $Script:Theme.LatestFg
                } elseif ($i % 2 -eq 1) {
                    $it.BackColor = $Script:Theme.RowAlt
                }
                [void]$lv.Items.Add($it)
                if ($isCur) { $it.Selected = $true }
                $i++
            }
        } finally {
            $lv.EndUpdate()
        }
    }

    $doSwitch = {
        if ($lv.SelectedItems.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('请先选中一个账号。', '提示', 'OK', 'Information') | Out-Null; return }
        $acc = $lv.SelectedItems[0].Tag
        if ($acc.id -eq $Script:AccountStore.ActiveId) { return }
        [void](Switch-ToAccount -AccountId $acc.id)
        & $refreshAccList
    }
    $lv.Add_DoubleClick($doSwitch)

    $mkBtn = {
        param($text, $x, $w, $preset, $anchor, $action)
        $b = New-Object ModernButton
        $b.Text = $text
        $b.Location = New-Object System.Drawing.Point((S $x), (S 374))
        $b.Size = New-Object System.Drawing.Size((S $w), (S 34))
        $b.Anchor = $anchor
        $b.ApplyPreset($preset, $Script:Theme.Canvas)
        $b.Add_Click($action)
        $dlg.Controls.Add($b)
        return $b
    }

    $null = & $mkBtn '切换使用'   16  98  'primary'   'Bottom,Left'  $doSwitch
    $null = & $mkBtn '添加账号…'  122 102 'secondary' 'Bottom,Left'  {
        if (Show-LoginDialog -DialogTitle '添加新 Apple ID') { & $refreshAccList }
    }
    $null = & $mkBtn '重新登录'   232 94  'secondary' 'Bottom,Left'  {
        if ($lv.SelectedItems.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('请先选中一个账号。', '提示', 'OK', 'Information') | Out-Null; return }
        $acc = $lv.SelectedItems[0].Tag
        if (Show-LoginDialog -PrefillEmail $acc.email -DefaultRegionCode $acc.regionCode -TargetAccountId $acc.id -DialogTitle '重新登录 Apple ID') { & $refreshAccList }
    }
    $null = & $mkBtn '移除账号'   334 94  'danger'    'Bottom,Left'  {
        if ($lv.SelectedItems.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('请先选中一个账号。', '提示', 'OK', 'Information') | Out-Null; return }
        $acc = $lv.SelectedItems[0].Tag
        $ans = [System.Windows.Forms.MessageBox]::Show("确定移除账号 $($acc.email)？`n仅清除该账号本地登录态，不影响其他账号。", '移除账号', 'YesNo', 'Question')
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
            Remove-SingleAccount -AccountId $acc.id
            & $refreshAccList
        }
    }
    $null = & $mkBtn '关闭'       574 90  'secondary' 'Bottom,Right' { $dlg.Close() }

    & $refreshAccList
    [void]$dlg.ShowDialog($form)
}

# ---------------------------------------------------------------- App Store 数据与图标

function Try-SelectRegionByUrl([string]$q) {
    if ($q -match 'apps\.apple\.com/([a-zA-Z]{2})/app/') {
        $code = $Matches[1].ToLowerInvariant()
        for ($i = 0; $i -lt $Script:Regions.Count; $i++) {
            if ($Script:Regions[$i].Code -eq $code) {
                if ($cboRegion.SelectedIndex -ne $i) {
                    Select-RegionByCode -Code $code -Silent $true
                    Log "已从链接自动识别商店区域：$($Script:Region.Name)（$code）"
                }
                break
            }
        }
    }
}

function Resolve-AppId([string]$q) {
    Try-SelectRegionByUrl $q
    if ($q -match 'id(\d{6,})') { return [long]$Matches[1] }
    if ($q -match '^(\d{6,})$') { return [long]$q }
    Log "按名称搜索（$($Script:Region.Name) $($Script:Region.Code)）：$q"
    $url = 'https://itunes.apple.com/search?term=' + [uri]::EscapeDataString($q) + "&country=$($Script:Region.Code)&entity=software&limit=15"
    $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 30
    $j = $r.Content | ConvertFrom-Json
    if ($j.resultCount -eq 0) { Log "没有搜索到：$q"; return $null }
    $results = @($j.results)
    if ($results.Count -eq 1) {
        Log "匹配到：$($results[0].trackName)（App ID $($results[0].trackId)）"
        return [long]$results[0].trackId
    }
    return (Show-AppPicker $results)
}

function Show-AppPicker($results) {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '选择要查询的应用'
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $dlg.ClientSize = New-Object System.Drawing.Size((S 680), (S 430))
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 580), (S 360))
    $dlg.StartPosition = 'CenterParent'
    $dlg.BackColor = $Script:Theme.Canvas
    $dlg.Font = $form.Font
    $dlg.Icon = $Script:AppIcon
    $dlg.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($dlg.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

    $lblTip = New-Object System.Windows.Forms.Label
    $lblTip.Text = "共匹配到 $($results.Count) 个应用（当前区域：$($Script:Region.Name)），双击或选中后点确定："
    $lblTip.ForeColor = $Script:Theme.TextMuted
    $lblTip.Location = New-Object System.Drawing.Point((S 16), (S 14))
    $lblTip.AutoSize = $true
    $dlg.Controls.Add($lblTip)

    $card = New-Object ModernCardPanel
    $card.Location = New-Object System.Drawing.Point((S 16), (S 40))
    $card.Size = New-Object System.Drawing.Size((S 648), (S 324))
    $card.Anchor = 'Top,Bottom,Left,Right'
    $card.OuterBackColor = $Script:Theme.Canvas
    $dlg.Controls.Add($card)

    $lv = New-Object ModernListView
    $lv.Location = New-Object System.Drawing.Point((S 10), (S 10))
    $lv.Size = New-Object System.Drawing.Size((S 628), (S 304))
    $lv.Anchor = 'Top,Bottom,Left,Right'
    $lv.View = [System.Windows.Forms.View]::Details
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.SetRowHeight((S 28))
    [void]$lv.Columns.Add('应用名称', (S 230))
    [void]$lv.Columns.Add('开发者', (S 160))
    [void]$lv.Columns.Add('当前版本', (S 80))
    [void]$lv.Columns.Add('价格', (S 66))
    [void]$lv.Columns.Add('App ID', (S 86))

    $idx = 0
    foreach ($r in $results) {
        $priceTxt = if ($r.formattedPrice) { [string]$r.formattedPrice } elseif ([double]$r.price -eq 0) { '免费' } else { [string]$r.price }
        $it = New-Object System.Windows.Forms.ListViewItem([string]$r.trackName)
        [void]$it.SubItems.Add([string]$r.sellerName)
        [void]$it.SubItems.Add("v$($r.version)")
        [void]$it.SubItems.Add($priceTxt)
        [void]$it.SubItems.Add([string]$r.trackId)
        $it.Tag = [long]$r.trackId
        if ($idx % 2 -eq 1) { $it.BackColor = $Script:Theme.RowAlt }
        [void]$lv.Items.Add($it)
        $idx++
    }
    if ($lv.Items.Count -gt 0) { $lv.Items[0].Selected = $true }
    $lv.Add_DoubleClick({
        if ($lv.SelectedItems.Count -gt 0) { $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.Close() }
    })
    $card.Controls.Add($lv)

    $ok = New-Object ModernButton
    $ok.Text = '确定'
    $ok.Location = New-Object System.Drawing.Point((S 472), (S 378))
    $ok.Size = New-Object System.Drawing.Size((S 92), (S 34))
    $ok.Anchor = 'Bottom,Right'
    $ok.ApplyPreset('primary', $Script:Theme.Canvas)
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK

    $cancel = New-Object ModernButton
    $cancel.Text = '取消'
    $cancel.Location = New-Object System.Drawing.Point((S 572), (S 378))
    $cancel.Size = New-Object System.Drawing.Size((S 92), (S 34))
    $cancel.Anchor = 'Bottom,Right'
    $cancel.ApplyPreset('secondary', $Script:Theme.Canvas)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

    $dlg.Controls.Add($ok); $dlg.Controls.Add($cancel)
    $dlg.AcceptButton = $ok; $dlg.CancelButton = $cancel

    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
    if ($lv.SelectedItems.Count -eq 0) { return $null }
    return [long]$lv.SelectedItems[0].Tag
}

function Get-AppInfo([long]$appId) {
    try {
        $r = Invoke-WebRequest -Uri "https://itunes.apple.com/lookup?id=$appId&country=$($Script:Region.Code)" -UseBasicParsing -TimeoutSec 20
        $j = $r.Content | ConvertFrom-Json
        if ($j.resultCount -gt 0) { return $j.results[0] }
    } catch { Log "lookup 失败：$($_.Exception.Message)" }
    return $null
}

function Set-AppCardIcon([string]$url) {
    $sz = S 52
    $newImg = $null
    if ($url) {
        try {
            $wc = New-Object System.Net.WebClient
            try {
                $bytes = $wc.DownloadData($url)
                $ms = New-Object System.IO.MemoryStream(, $bytes)
                try {
                    $raw = [System.Drawing.Image]::FromStream($ms)
                    try { $newImg = [UiKit]::CreateRoundedAppIcon($raw, $sz) } finally { $raw.Dispose() }
                } finally { $ms.Dispose() }
            } finally { $wc.Dispose() }
        } catch { }
    }
    if (-not $newImg) { $newImg = [UiKit]::CreatePlaceholderAppIcon($sz) }
    $old = $picAppIcon.Image
    $picAppIcon.Image = $newImg
    if ($old) { try { $old.Dispose() } catch { } }
}

function Get-VersionHistory([long]$appId) {
    $cands = @($Script:Region.Suffix, '19,29', '1,29', '2,29', '0,29', '19,32', '1,32', '2,32') | Select-Object -Unique
    $lastErr = ''
    foreach ($suf in $cands) {
        $headers = @{
            'X-Apple-Store-Front' = "$($Script:Region.StoreFront)-$suf"
            'X-Apple-Client-Info' = $Script:UA
            'User-Agent'          = $Script:UA
        }
        try {
            $r = Invoke-WebRequest -Uri "https://itunes.apple.com/WebObjects/MZStore.woa/wa/viewSoftware?id=$appId&mt=8" -UseBasicParsing -Headers $headers -TimeoutSec 25
        } catch {
            $lastErr = $_.Exception.Message
            continue
        }
        $raw = [string]$r.Content
        if (-not $raw.TrimStart().StartsWith('{')) { $lastErr = '响应不是 JSON（该区域商店可能没有这个 App）'; continue }
        try { $j = $raw | ConvertFrom-Json } catch { $lastErr = '响应解析失败'; continue }
        $hist = @()
        if ($j.pageData -and $j.pageData.versionHistory) { $hist = @($j.pageData.versionHistory) }
        $curExt = $null; $available = $false
        try {
            $node = $j.storePlatformData.'product-dv'.results.PSObject.Properties[[string]$appId]
            if ($node -and $node.Value) {
                $available = $true
                foreach ($o in @($node.Value.offers)) {
                    if ($o -and $o.version -and $o.version.externalId) { $curExt = [string]$o.version.externalId; break }
                }
                if (-not $curExt -and $raw -match '"version":\{"display":"[^"]*","externalId":(\d+)\}') { $curExt = $Matches[1] }
            }
        } catch { }
        if (-not $available) {
            return @{ History = @(); CurrentExternalId = $null; Available = $false; Message = "「$($Script:Region.Name)」商店里没有这个 App" }
        }
        return @{ History = $hist; CurrentExternalId = $curExt; Available = $true; Message = '' }
    }
    return @{ History = @(); CurrentExternalId = $null; Available = $false; Message = "取不到版本历史：$lastErr" }
}

function Get-VersionNames {
    param([long]$AppId, [bool]$ForceRefresh = $false)
    $cacheFile = Join-Path $Script:StateHome ("versions-$AppId.json")
    if (-not $ForceRefresh -and (Test-Path -LiteralPath $cacheFile)) {
        try {
            $c = Get-Content -LiteralPath $cacheFile -Raw | ConvertFrom-Json
            if ($c.savedAt -and ((Get-Date) - [datetime]$c.savedAt).TotalDays -lt 7) {
                $cached = @($c.versions)
                Log "已命中本地版本号缓存（$($cached.Count) 个版本，有效期 7 天，免并发请求）。"
                return $cached
            }
        } catch { }
    }
    Log "正在获取全部版本号（$($Script:VersionWorkers) 路并发，可随时取消或切换并发路数）…"
    if ($lblStatus) { $lblStatus.Text = "获取全部版本号中（$($Script:VersionWorkers) 路并发）…" }
    $res = Invoke-Ipatool -Arguments @('list-version-names', '-i', "$AppId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProgressLabel $lblStatus -ProgressPrefix '获取版本号' -Cancellable $true
    if ($lblStatus) { $lblStatus.Text = '就绪' }
    if ($res.Cancelled) { Log '已取消版本号获取，将仅使用页面历史对齐。'; return $null }
    $j = Get-IpatoolJson $res.All
    if (-not ($j -and $j.success)) { Log "获取版本号失败：$(Get-IpatoolError $res)"; return $null }
    $versions = @($j.versions)
    try { @{ savedAt = (Get-Date).ToString('o'); versions = $versions } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $cacheFile -Encoding UTF8 } catch { }
    return $versions
}

function Render-VersionList {
    $kw = if ($txtFilter) { $txtFilter.Text.Trim() } else { '' }
    $lvVersions.BeginUpdate()
    try {
        $lvVersions.Items.Clear()
        $shown = 0
        foreach ($row in $Script:AllVersions) {
            if ($kw) {
                $hit = ($row.Version.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or
                       ($row.Ext.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or
                       ($row.FullNotes.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or
                       ($row.DateStr.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0)
                if (-not $hit) { continue }
            }
            $item = New-Object System.Windows.Forms.ListViewItem($row.Display)
            [void]$item.SubItems.Add($row.DateStr)
            [void]$item.SubItems.Add($row.Ext)
            [void]$item.SubItems.Add($row.ShortNotes)
            $item.Tag = $row
            if ($row.IsLatest) {
                $item.BackColor = $Script:Theme.LatestBg
                $item.ForeColor = $Script:Theme.LatestFg
            } elseif ($shown % 2 -eq 1) {
                $item.BackColor = $Script:Theme.RowAlt
            }
            [void]$lvVersions.Items.Add($item)
            $shown++
        }
        if ($lvVersions.Items.Count -gt 0) {
            $lvVersions.Items[0].Selected = $true
            $lvVersions.Items[0].Focused = $true
        }
    } finally {
        $lvVersions.EndUpdate()
    }
    $total = $Script:AllVersions.Count
    if ($total -eq 0) {
        $lblVerCount.Text = '暂无版本数据'
    } elseif ($kw) {
        $lblVerCount.Text = "筛选匹配 $shown / 共 $total 个版本"
    } else {
        $lblVerCount.Text = "共 $total 个历史版本 · 双击或右键可下载"
    }
}

function Load-Versions {
    param([long]$AppId, [bool]$ForceRefresh = $false)
    $lblAppTitle.Text = '正在加载应用信息…'
    $lblAppMeta.Text = "App ID: $AppId  ·  查询区域：$($Script:Region.Name)"
    $lvVersions.Items.Clear()
    $Script:AllVersions = @()
    $Script:CurrentApp = $null
    if ($txtFilter) { $txtFilter.Text = '' }
    Set-AppCardIcon ''
    [System.Windows.Forms.Application]::DoEvents()

    $info = Get-AppInfo $AppId
    $name = if ($info) { [string]$info.trackName } else { "App $AppId" }
    $price = 0
    if ($info -and $info.price) { $price = [double]$info.price }
    $priceLabel = if ($info -and $info.formattedPrice) { [string]$info.formattedPrice } elseif ($price -eq 0) { '免费' } else { "$price" }
    $Script:CurrentApp = @{ Id = $AppId; Name = $name; Price = $price; Info = $info }

    $lblAppTitle.Text = "$name    [$priceLabel]"
    $metaParts = @("App ID: $AppId", "区域：$($Script:Region.Name)")
    if ($info) {
        if ($info.sellerName) { $metaParts += "开发者：$($info.sellerName)" }
        if ($info.version) { $metaParts += "当前 v$($info.version)" }
        if ($info.minimumOsVersion) { $metaParts += "最低 iOS $($info.minimumOsVersion)" }
        if ($info.fileSizeBytes) {
            $fsz = Format-Bytes ([long]$info.fileSizeBytes)
            if ($fsz) { $metaParts += "约 $fsz" }
        }
        $iconUrl = if ($info.artworkUrl100) { [string]$info.artworkUrl100 } elseif ($info.artworkUrl60) { [string]$info.artworkUrl60 } else { '' }
        Set-AppCardIcon $iconUrl
    }
    $lblAppMeta.Text = $metaParts -join '  ·  '
    $toolTip.SetToolTip($lblAppMeta, $lblAppMeta.Text)

    $vh = Get-VersionHistory $AppId
    if ($vh.Available -eq $false) { Log "提示：$($vh.Message)（版本号可能显示为「未知」，External ID 仍可下载）" }

    $lblStatus.Text = '正在获取历史版本列表…'
    $lvres = Invoke-Ipatool -Arguments @('list-versions', '-i', "$AppId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProgressLabel $lblStatus -ProgressPrefix '获取版本列表' -Cancellable $true
    if ($lvres.Cancelled) { $lblStatus.Text = '已取消查询'; Log '已取消版本列表查询。'; return }
    $j = Get-IpatoolJson $lvres.All

    if (-not ($j -and $j.success)) {
        $errText = Get-IpatoolError $lvres
        if ($lvres.All -match 'license') {
            if ($price -eq 0) {
                Log '该 App 还没加入你的账号，正在免费获取授权…'
                $pr = Invoke-Ipatool -Arguments @('purchase', '-i', "$AppId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProgressLabel $lblStatus -ProgressPrefix '获取免费授权' -Cancellable $true
                $pj = Get-IpatoolJson $pr.All
                if ($pj -and $pj.success) {
                    $lvres = Invoke-Ipatool @('list-versions', '-i', "$AppId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
                    $j = Get-IpatoolJson $lvres.All
                } else {
                    Log "获取授权失败：$(Get-IpatoolError $pr)"
                }
            } else {
                Log '该 App 是付费应用且不在你的账号名下：请先在 App Store 里购买，再回来查询。'
            }
        }
        if (-not ($j -and $j.success)) {
            Log "获取版本列表失败：$errText"
            $lblStatus.Text = '获取版本列表失败'
            return
        }
    }

    $ids = @($j.externalVersionIdentifiers)
    if ($ids.Count -eq 0) { Log '该 App 没有返回任何历史版本。'; $lblStatus.Text = '无历史版本'; return }
    $hist = @($vh.History)
    if ($hist.Count -eq 0) { Log '提示：页面没有返回版本历史（日期/更新说明会为空），可切换区域后重试。' }

    $histByVersion = @{}
    foreach ($h in $hist) { $histByVersion[[string]$h.versionString] = $h }

    $verById = @{}
    $names = Get-VersionNames -AppId $AppId -ForceRefresh $ForceRefresh
    if ($names) {
        foreach ($n in $names) { $verById[[string]$n.externalVersionId] = [string]$n.version }
        Log "已获取 $($verById.Count) 个版本的版本号。"
    } else {
        Log '提示：取不到全部版本号，仅用页面上的最近 25 条历史对齐。'
    }

    $reverse = $false
    if ($vh.CurrentExternalId) {
        $idx = [Array]::IndexOf($ids, [string]$vh.CurrentExternalId)
        if ($idx -eq ($ids.Count - 1)) { $reverse = $true }
    }

    $order = if ($reverse) { ($ids.Count - 1)..0 } else { 0..($ids.Count - 1) }
    $newestIndex = if ($reverse) { $ids.Count - 1 } else { 0 }

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($i in $order) {
        $ext = [string]$ids[$i]
        $verStr = '（未知）'
        if ($verById.ContainsKey($ext)) {
            $verStr = $verById[$ext]
        } else {
            $hi = if ($reverse) { $ids.Count - 1 - $i } else { $i }
            if ($hi -ge 0 -and $hi -lt $hist.Count) { $verStr = [string]$hist[$hi].versionString }
        }
        $dateStr = ''; $fullNotes = ''; $shortNotes = ''
        if ($histByVersion.ContainsKey($verStr)) {
            $h = $histByVersion[$verStr]
            try { $dateStr = ([datetime]::Parse([string]$h.releaseDate, [System.Globalization.CultureInfo]::InvariantCulture)).ToLocalTime().ToString('yyyy-MM-dd') } catch { $dateStr = [string]$h.releaseDate }
            $fullNotes = ([string]$h.releaseNotes).Trim()
            $shortNotes = ($fullNotes -replace '\s+', ' ')
            if ($shortNotes.Length -gt 120) { $shortNotes = $shortNotes.Substring(0, 120) + '…' }
        }
        $isLatest = ($i -eq $newestIndex)
        $display = if ($isLatest) { "$verStr  [最新]" } else { $verStr }
        $rows.Add([pscustomobject]@{
            Ext        = $ext
            Version    = $verStr
            Display    = $display
            DateStr    = $dateStr
            ShortNotes = $shortNotes
            FullNotes  = $fullNotes
            IsLatest   = $isLatest
        })
    }
    $Script:AllVersions = $rows.ToArray()
    Render-VersionList
    Log "共 $($ids.Count) 个历史版本，已列出。双击某一行即可下载。"
    $lblStatus.Text = "就绪：$name 共 $($ids.Count) 个版本"
}

function Show-ReleaseNotesDialog($row) {
    $d = New-Object System.Windows.Forms.Form
    $d.Text = "更新说明 - $($row.Version)"
    $d.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $d.ClientSize = New-Object System.Drawing.Size((S 520), (S 360))
    $d.StartPosition = 'CenterParent'
    $d.BackColor = $Script:Theme.Canvas
    $d.Font = $form.Font
    $d.Icon = $Script:AppIcon
    $d.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($d.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

    $lblHead = New-Object System.Windows.Forms.Label
    $datePart = if ($row.DateStr) { " · 发布于 $($row.DateStr)" } else { '' }
    $lblHead.Text = "版本 $($row.Version)$datePart  (External ID: $($row.Ext))"
    $lblHead.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $lblHead.ForeColor = $Script:Theme.TextPrimary
    $lblHead.Location = New-Object System.Drawing.Point((S 16), (S 14))
    $lblHead.AutoSize = $true
    $d.Controls.Add($lblHead)

    $card = New-Object ModernCardPanel
    $card.Location = New-Object System.Drawing.Point((S 16), (S 42))
    $card.Size = New-Object System.Drawing.Size((S 488), (S 256))
    $card.Anchor = 'Top,Bottom,Left,Right'
    $card.OuterBackColor = $Script:Theme.Canvas
    $d.Controls.Add($card)

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Location = New-Object System.Drawing.Point((S 12), (S 12))
    $tb.Size = New-Object System.Drawing.Size((S 464), (S 232))
    $tb.Anchor = 'Top,Bottom,Left,Right'
    $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.ScrollBars = 'Vertical'
    $tb.BorderStyle = 'None'; $tb.BackColor = [System.Drawing.Color]::White
    $tb.ForeColor = $Script:Theme.TextPrimary
    $tb.Text = if ($row.FullNotes) { $row.FullNotes } else { 'App Store 未提供此版本的更新说明（仅保留最近 25 个版本的更新说明）。' }
    $card.Controls.Add($tb)

    $btnClose = New-Object ModernButton
    $btnClose.Text = '关闭'
    $btnClose.Location = New-Object System.Drawing.Point((S 416), (S 312))
    $btnClose.Size = New-Object System.Drawing.Size((S 88), (S 34))
    $btnClose.Anchor = 'Bottom,Right'
    $btnClose.ApplyPreset('primary', $Script:Theme.Canvas)
    $btnClose.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $d.Controls.Add($btnClose)
    $d.AcceptButton = $btnClose; $d.CancelButton = $btnClose

    [void]$d.ShowDialog($form)
}

function Invoke-AsyncZipRepack {
    param(
        [string]$SrcPath,
        [string]$DstPath,
        [bool]$RemoveMetadata = $false,
        [byte[]]$ReplaceMetadata = $null,
        [System.Windows.Forms.Label]$StatusLbl = $null,
        [string]$Prefix = '重新打包 IPA'
    )
    $prog = New-Object int[] 1
    $prog[0] = 0
    $task = [IpaZip]::RepackAsync($SrcPath, $DstPath, $RemoveMetadata, $ReplaceMetadata, $prog)
    Set-ProgressState -Active $true -Marquee $false -Value 0 -Cancellable $false
    try {
        while (-not $task.IsCompleted) {
            $pct = $prog[0]
            if ($progBar) { $progBar.Value = $pct }
            if ($StatusLbl) { $StatusLbl.Text = "$Prefix… $pct%" }
            [System.Windows.Forms.Application]::DoEvents()
            [System.Threading.Thread]::Sleep(60)
        }
        $null = $task.GetAwaiter().GetResult()
    } finally {
        Set-ProgressState -Active $false
    }
}

function Start-Download {
    if ($Script:IsBusy) { return }
    if (-not $Script:CurrentApp) { [System.Windows.Forms.MessageBox]::Show('请先查询应用。', '提示', 'OK', 'Information') | Out-Null; return }
    if (-not $lvVersions.SelectedItems.Count) { [System.Windows.Forms.MessageBox]::Show('请先在列表中选择一个版本。', '提示', 'OK', 'Information') | Out-Null; return }
    $row = $lvVersions.SelectedItems[0].Tag
    $ext = $row.Ext
    $ver = $row.Version
    $app = $Script:CurrentApp

    $safe = ($app.Name -replace '[\\/:*?"<>|]', '_').Trim()
    if ($safe.Length -gt 60) { $safe = $safe.Substring(0, 60) }
    $out = Join-Path $Script:DownloadDir ("{0}_{1}_{2}.ipa" -f $safe, $ver, $ext)
    $n = 1
    while (Test-Path -LiteralPath $out) {
        $out = Join-Path $Script:DownloadDir ("{0}_{1}_{2}_{3}.ipa" -f $safe, $ver, $ext, $n)
        $n++
    }
    $a = @('download', '-i', "$($app.Id)", '--external-version-id', $ext, '-o', $out, '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
    if ($app.Price -eq 0) { $a += '--purchase' }

    Set-Busy $true
    try {
        $lblStatus.Text = "正在下载 $ver…"
        Log "开始下载：$($app.Name)  $ver  (External ID $ext)"
        $res = Invoke-Ipatool -Arguments $a -ProgressFile $out -ProgressLabel $lblStatus -ProgressPrefix ("下载 $ver") -Cancellable $true

        if ($res.Cancelled) {
            $lblStatus.Text = '下载已取消'
            Log "已取消下载：$($app.Name) $ver（已清理未完成文件）"
            return
        }

        $j = Get-IpatoolJson $res.All
        if ($j -and $j.success -and (Test-Path -LiteralPath $out)) {
            try {
                Log '正在重新打包 IPA（去掉 data descriptor、恢复 Unix 权限位）…'
                Repair-IpaZip -IpaPath $out -StatusLbl $lblStatus
                Log '重新打包完成，兼容 爱思助手 / iMazing / iOS 直接安装。'
            } catch {
                Log "重新打包失败（保留原始 IPA）：$($_.Exception.Message)"
            }
            $size = (Get-Item -LiteralPath $out).Length
            $mb = [math]::Round($size / 1MB, 1)
            $lblStatus.Text = "下载完成：$(Split-Path $out -Leaf)（$mb MB）"
            Log "下载完成：$out（$mb MB）"
        } else {
            $lblStatus.Text = '下载失败'
            $msg = Get-IpatoolError $res
            Log "下载失败：$msg"
            [System.Windows.Forms.MessageBox]::Show("下载失败：`n$msg", '下载失败', 'OK', 'Error') | Out-Null
        }
    } finally {
        Set-Busy $false
    }
}

# ---------------------------------------------------------------- IPA 去更新 / 伪装旧版 / 清账号

function Get-IpaFakeOldBytes {
    param([byte[]]$Bytes)
    if ([IpaPlistTool]::IsBinary($Bytes)) {
        $info = ''
        $new = [IpaPlistTool]::MakeFakeOld($Bytes, [ref]$info)
        return @{ Bytes = $new; Info = $info }
    }
    $text = [Text.Encoding]::UTF8.GetString($Bytes)
    $m = [regex]::Match($text, '(?s)<key>softwareVersionExternalIdentifiers</key>\s*<array>\s*<integer>(\d+)</integer>')
    if (-not $m.Success) { throw 'iTunesMetadata.plist 里没有 softwareVersionExternalIdentifiers 数组' }
    $oldest = $m.Groups[1].Value
    $m2 = [regex]::Match($text, '(?s)(<key>softwareVersionExternalIdentifier</key>\s*<integer>)(\d+)(</integer>)')
    if (-not $m2.Success) { throw 'iTunesMetadata.plist 里没有 softwareVersionExternalIdentifier' }
    $cur = $m2.Groups[2].Value
    $newText = $text.Substring(0, $m2.Groups[2].Index) + $oldest + $text.Substring($m2.Groups[2].Index + $m2.Groups[2].Length)
    return @{ Bytes = [Text.Encoding]::UTF8.GetBytes($newText); Info = "softwareVersionExternalIdentifier $cur -> $oldest" }
}

function Remove-PlistKey {
    param($Dict, [string]$Key)
    $children = @($Dict.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
    for ($i = 0; $i -lt $children.Count - 1; $i++) {
        if ($children[$i].Name -eq 'key' -and $children[$i].InnerText -eq $Key) {
            [void]$Dict.RemoveChild($children[$i + 1])
            [void]$Dict.RemoveChild($children[$i])
            return $true
        }
    }
    return $false
}

function Get-IpaStripAcctBytes {
    param([byte[]]$Bytes)
    if ([IpaPlistTool]::IsBinary($Bytes)) {
        $info = ''
        $new = [IpaPlistTool]::StripAccountInfo($Bytes, [ref]$info)
        return @{ Bytes = $new; Info = $info }
    }
    $text = [Text.Encoding]::UTF8.GetString($Bytes)
    $doc = New-Object System.Xml.XmlDocument
    $doc.XmlResolver = $null
    $doc.PreserveWhitespace = $true
    $doc.LoadXml($text)
    $rootDict = $doc.SelectSingleNode('/plist/dict')
    if (-not $rootDict) { throw 'iTunesMetadata.plist 结构不符合预期' }
    $removed = 0
    foreach ($k in @('appleId', 'apple-id', 'userName')) {
        if (Remove-PlistKey -Dict $rootDict -Key $k) { $removed++ }
    }
    $children = @($rootDict.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
    for ($i = 0; $i -lt $children.Count - 1; $i++) {
        if ($children[$i].Name -eq 'key' -and $children[$i].InnerText -eq 'com.apple.iTunesStore.downloadInfo') {
            $sub = $children[$i + 1]
            if ($sub.Name -eq 'dict' -and (Remove-PlistKey -Dict $sub -Key 'accountInfo')) { $removed++ }
        }
    }
    return @{ Bytes = [Text.Encoding]::UTF8.GetBytes($doc.OuterXml); Info = "移除账号字段 $removed 个" }
}

function Invoke-IpaTransform {
    param(
        [string]$IpaPath,
        [ValidateSet('deupdate', 'fakeold', 'stripacct')][string]$Mode,
        [System.Windows.Forms.Label]$StatusLbl = $null
    )
    $dir = Split-Path -Parent $IpaPath
    $base = [IO.Path]::GetFileNameWithoutExtension($IpaPath)
    $base = $base -replace '(_去更新|_伪旧版|_清账号)(_\d+)?$', ''
    $suffix = if ($Mode -eq 'deupdate') { '_去更新' } elseif ($Mode -eq 'fakeold') { '_伪旧版' } else { '_清账号' }
    $out = Join-Path $dir ($base + $suffix + '.ipa')
    $n = 1
    while (Test-Path -LiteralPath $out) { $out = Join-Path $dir ($base + $suffix + "_$n.ipa"); $n++ }

    $newMeta = $null; $info = ''
    $z = [IO.Compression.ZipFile]::OpenRead($IpaPath)
    try {
        $meta = $z.GetEntry('iTunesMetadata.plist')
        if ($Mode -eq 'deupdate') {
            if (-not $meta) { return @{ Ok = $true; Out = $null; Info = '该 IPA 没有 iTunesMetadata.plist，已经是去更新状态' } }
        } else {
            if (-not $meta) { throw '该 IPA 没有 iTunesMetadata.plist，无法处理' }
            $ms = New-Object IO.MemoryStream
            $s = $meta.Open()
            try { $s.CopyTo($ms) } finally { $s.Close() }
            if ($Mode -eq 'fakeold') { $r = Get-IpaFakeOldBytes -Bytes $ms.ToArray() }
            else { $r = Get-IpaStripAcctBytes -Bytes $ms.ToArray() }
            $newMeta = $r.Bytes; $info = $r.Info
        }
    } finally { $z.Dispose() }

    Invoke-AsyncZipRepack -SrcPath $IpaPath -DstPath $out -RemoveMetadata ($Mode -eq 'deupdate') -ReplaceMetadata $newMeta -StatusLbl $StatusLbl -Prefix ("正在处理 $([IO.Path]::GetFileName($IpaPath))")
    return @{ Ok = $true; Out = $out; Info = $info }
}

function Repair-IpaZip {
    param([string]$IpaPath, [System.Windows.Forms.Label]$StatusLbl = $null)
    $tmp = $IpaPath + '.repack'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    Invoke-AsyncZipRepack -SrcPath $IpaPath -DstPath $tmp -RemoveMetadata $false -ReplaceMetadata $null -StatusLbl $StatusLbl -Prefix '修复 IPA 结构与权限'
    Remove-Item -LiteralPath $IpaPath -Force
    Move-Item -LiteralPath $tmp -Destination $IpaPath -Force
}

function Show-DownloadedDialog {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '已下载 IPA 处理（去更新提示 / 伪装旧版 / 清除账号信息）'
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $dlg.ClientSize = New-Object System.Drawing.Size((S 860), (S 520))
    $dlg.MinimumSize = New-Object System.Drawing.Size((S 760), (S 430))
    $dlg.StartPosition = 'CenterParent'
    $dlg.BackColor = $Script:Theme.Canvas
    $dlg.Font = $form.Font
    $dlg.Icon = $Script:AppIcon
    $dlg.AllowDrop = $true
    $dlg.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($dlg.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

    $lblTop = New-Object System.Windows.Forms.Label
    $lblTop.Text = '支持多选批量处理，也可直接将任意 .ipa 文件拖入此窗口'
    $lblTop.ForeColor = $Script:Theme.TextMuted
    $lblTop.Location = New-Object System.Drawing.Point((S 16), (S 14))
    $lblTop.AutoSize = $true
    $dlg.Controls.Add($lblTop)

    $card = New-Object ModernCardPanel
    $card.Location = New-Object System.Drawing.Point((S 16), (S 38))
    $card.Size = New-Object System.Drawing.Size((S 828), (S 384))
    $card.Anchor = 'Top,Bottom,Left,Right'
    $card.OuterBackColor = $Script:Theme.Canvas
    $dlg.Controls.Add($card)

    $lv = New-Object ModernListView
    $lv.Location = New-Object System.Drawing.Point((S 10), (S 10))
    $lv.Size = New-Object System.Drawing.Size((S 808), (S 364))
    $lv.Anchor = 'Top,Bottom,Left,Right'
    $lv.View = [System.Windows.Forms.View]::Details
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $true
    $lv.HideSelection = $false
    $lv.SetRowHeight((S 28))
    [void]$lv.Columns.Add('文件名', (S 430))
    [void]$lv.Columns.Add('元数据状态', (S 130))
    [void]$lv.Columns.Add('大小', (S 90))
    [void]$lv.Columns.Add('修改时间', (S 148))
    $card.Controls.Add($lv)

    $ctxIpa = New-Object System.Windows.Forms.ContextMenuStrip
    $miOpenLoc = $ctxIpa.Items.Add('在资源管理器中定位')
    $miOpenLoc.Add_Click({
        if ($lv.SelectedItems.Count -gt 0) {
            $p = [string]$lv.SelectedItems[0].Tag
            if (Test-Path -LiteralPath $p) { Start-Process 'explorer.exe' -ArgumentList "/select,`"$p`"" }
        }
    })
    $lv.ContextMenuStrip = $ctxIpa

    $defaultHint = '去更新 = 删除 iTunesMetadata.plist；伪旧版 = 改写为最旧版本 ID；清账号 = 移除邮箱/DSID（发给别人前使用）。'
    $lblInfo = New-Object System.Windows.Forms.Label
    $lblInfo.Text = $defaultHint
    $lblInfo.ForeColor = $Script:Theme.TextMuted
    $lblInfo.Location = New-Object System.Drawing.Point((S 16), (S 432))
    $lblInfo.Size = New-Object System.Drawing.Size((S 828), (S 22))
    $lblInfo.Anchor = 'Bottom,Left,Right'
    $lblInfo.AutoEllipsis = $true
    $dlg.Controls.Add($lblInfo)

    $Script:DlgState = @{ Form = $dlg; Lv = $lv; Info = $lblInfo; Hint = $defaultHint; ExtraFiles = New-Object System.Collections.Generic.List[string] }

    $addIpaRow = {
        param([System.IO.FileInfo]$f, [int]$idx)
        $status = [IpaZip]::InspectIpaStatus($f.FullName)
        $it = New-Object System.Windows.Forms.ListViewItem($f.Name)
        [void]$it.SubItems.Add($status)
        [void]$it.SubItems.Add(('{0:N1} MB' -f ($f.Length / 1MB)))
        [void]$it.SubItems.Add($f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
        $it.Tag = $f.FullName
        if ($status -match '含账号') { $it.ForeColor = [System.Drawing.Color]::FromArgb(180, 83, 9) }
        elseif ($status -eq '已去更新' -or $status -match '已清账号') { $it.ForeColor = [System.Drawing.Color]::FromArgb(5, 122, 85) }
        if ($idx % 2 -eq 1) { $it.BackColor = $Script:Theme.RowAlt }
        [void]$Script:DlgState.Lv.Items.Add($it)
    }

    $Script:DlgRefresh = {
        $lv = $Script:DlgState.Lv
        $lv.BeginUpdate()
        try {
            $lv.Items.Clear()
            $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            $idx = 0
            foreach ($f in (Get-ChildItem -LiteralPath $Script:DownloadDir -Filter '*.ipa' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
                [void]$seen.Add($f.FullName)
                & $addIpaRow $f $idx
                $idx++
            }
            foreach ($ep in $Script:DlgState.ExtraFiles) {
                if ((Test-Path -LiteralPath $ep) -and -not $seen.Contains($ep)) {
                    [void]$seen.Add($ep)
                    & $addIpaRow (Get-Item -LiteralPath $ep) $idx
                    $idx++
                }
            }
        } finally {
            $lv.EndUpdate()
        }
    }

    $Script:DlgAct = {
        param([string]$mode)
        $lv = $Script:DlgState.Lv; $dlg = $Script:DlgState.Form; $lblInfo = $Script:DlgState.Info
        if ($lv.SelectedItems.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('请先选中一个或多个 IPA。', '提示', 'OK', 'Information') | Out-Null; return }
        $what = if ($mode -eq 'deupdate') { '去更新提示' } elseif ($mode -eq 'fakeold') { '伪装旧版' } else { '清除账号信息' }
        $targets = @()
        foreach ($si in $lv.SelectedItems) { $targets += [string]$si.Tag }
        $results = @()
        try {
            $dlg.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            foreach ($b in $dlg.Controls) { if ($b -is [ModernButton]) { $b.Enabled = $false } }
            $done = 0
            foreach ($path in $targets) {
                $done++
                Log "处理 ($done/$($targets.Count))：$([IO.Path]::GetFileName($path)) → $what"
                $r = Invoke-IpaTransform -IpaPath $path -Mode $mode -StatusLbl $lblInfo
                if ($r.Out) {
                    Log "完成：$(Split-Path $r.Out -Leaf)  $($r.Info)"
                    $results += "✔ $(Split-Path $r.Out -Leaf)  ($($r.Info))"
                } else {
                    Log $r.Info
                    $results += "• $([IO.Path]::GetFileName($path))：$($r.Info)"
                }
            }
            & $Script:DlgRefresh
            [System.Windows.Forms.MessageBox]::Show(($results -join "`n"), "$what - 完成", 'OK', 'Information') | Out-Null
        } catch {
            Log "处理失败：$($_.Exception.Message)"
            [System.Windows.Forms.MessageBox]::Show("处理失败：`n$($_.Exception.Message)", '出错', 'OK', 'Error') | Out-Null
        } finally {
            $dlg.Cursor = [System.Windows.Forms.Cursors]::Default
            foreach ($b in $dlg.Controls) { if ($b -is [ModernButton]) { $b.Enabled = $true } }
            $lblInfo.Text = $Script:DlgState.Hint
        }
    }

    $dlg.Add_DragEnter({
        param($s, $e)
        if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
            $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy
        }
    })
    $dlg.Add_DragDrop({
        param($s, $e)
        $files = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
        $added = 0
        foreach ($f in $files) {
            if ($f -like '*.ipa' -and (Test-Path -LiteralPath $f)) {
                if (-not $Script:DlgState.ExtraFiles.Contains($f)) {
                    $Script:DlgState.ExtraFiles.Add($f)
                    $added++
                }
            }
        }
        if ($added -gt 0) { & $Script:DlgRefresh }
    })

    $mkDlgBtn = {
        param($text, $x, $w, $preset, $anchor, $action)
        $b = New-Object ModernButton
        $b.Text = $text
        $b.Location = New-Object System.Drawing.Point((S $x), (S 468))
        $b.Size = New-Object System.Drawing.Size((S $w), (S 34))
        $b.Anchor = $anchor
        $b.ApplyPreset($preset, $Script:Theme.Canvas)
        $b.Add_Click($action)
        $dlg.Controls.Add($b)
        return $b
    }

    $null = & $mkDlgBtn '去更新提示'   16  108 'primary'   'Bottom,Left'  { & $Script:DlgAct 'deupdate' }
    $null = & $mkDlgBtn '伪装旧版'     132 96  'secondary' 'Bottom,Left'  { & $Script:DlgAct 'fakeold' }
    $null = & $mkDlgBtn '清除账号信息' 236 116 'secondary' 'Bottom,Left'  { & $Script:DlgAct 'stripacct' }
    $null = & $mkDlgBtn '添加 IPA…'    360 98  'secondary' 'Bottom,Left'  {
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Filter = 'IPA 文件 (*.ipa)|*.ipa'
        $ofd.Multiselect = $true
        if ($ofd.ShowDialog($Script:DlgState.Form) -eq [System.Windows.Forms.DialogResult]::OK) {
            foreach ($p in $ofd.FileNames) {
                if (-not $Script:DlgState.ExtraFiles.Contains($p)) { $Script:DlgState.ExtraFiles.Add($p) }
            }
            & $Script:DlgRefresh
        }
    }
    $null = & $mkDlgBtn '刷新'         572 74  'secondary' 'Bottom,Right' { & $Script:DlgRefresh }
    $null = & $mkDlgBtn '打开目录'     654 92  'secondary' 'Bottom,Right' { Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:DownloadDir }
    $null = & $mkDlgBtn '关闭'         754 90  'secondary' 'Bottom,Right' { $Script:DlgState.Form.Close() }

    & $Script:DlgRefresh
    [void]$dlg.ShowDialog($form)
}

# ---------------------------------------------------------------- 主窗口构建

$form = New-Object System.Windows.Forms.Form
$form.Text = '旧版应用下载助手'
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
$form.ClientSize = New-Object System.Drawing.Size((S 1040), (S 740))
$form.MinimumSize = New-Object System.Drawing.Size((S 900), (S 620))
$form.StartPosition = 'CenterScreen'
$form.BackColor = $Script:Theme.Canvas
$form.ForeColor = $Script:Theme.TextPrimary
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$form.Icon = $Script:AppIcon
$form.Add_HandleCreated({ [UiKit]::ApplyWin11Chrome($form.Handle, $Script:Theme.Canvas, $Script:Theme.Border) })

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.AutoPopDelay = 8000
$toolTip.InitialDelay = 400

# 1. 顶部栏（品牌 + 账号状态胶囊 + 区域选择 + 账号操作）
$picBrand = New-Object System.Windows.Forms.PictureBox
$picBrand.Location = New-Object System.Drawing.Point((S 16), (S 16))
$picBrand.Size = New-Object System.Drawing.Size((S 28), (S 28))
$picBrand.SizeMode = 'StretchImage'
$picBrand.BackColor = $Script:Theme.Canvas
$picBrand.Image = [UiKit]::CreateBrandBitmapFromFile($Script:AppIconPath, (S 30))
$form.Controls.Add($picBrand)

$lblBrand = New-Object System.Windows.Forms.Label
$lblBrand.Text = '旧版应用下载助手'
$lblBrand.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 12, [System.Drawing.FontStyle]::Bold)
$lblBrand.ForeColor = $Script:Theme.TextPrimary
$lblBrand.BackColor = $Script:Theme.Canvas
$lblBrand.Location = New-Object System.Drawing.Point((S 50), (S 18))
$lblBrand.AutoSize = $true
$form.Controls.Add($lblBrand)

$pillAccount = New-Object StatusPill
$pillAccount.Text = '检查登录状态…'
$pillAccount.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$pillAccount.Location = New-Object System.Drawing.Point((S 216), (S 16))
$pillAccount.Size = New-Object System.Drawing.Size((S 250), (S 28))
$pillAccount.OuterBackColor = $Script:Theme.Canvas
$form.Controls.Add($pillAccount)

$lblRegion = New-Object System.Windows.Forms.Label
$lblRegion.Text = '商店区域'
$lblRegion.ForeColor = $Script:Theme.TextMuted
$lblRegion.BackColor = $Script:Theme.Canvas
$lblRegion.Location = New-Object System.Drawing.Point((S 588), (S 22))
$lblRegion.AutoSize = $true
$lblRegion.Anchor = 'Top,Right'
$form.Controls.Add($lblRegion)

$cboRegion = New-Object System.Windows.Forms.ComboBox
$cboRegion.DropDownStyle = 'DropDownList'
$cboRegion.FlatStyle = 'Flat'
$cboRegion.BackColor = [System.Drawing.Color]::White
$cboRegion.ForeColor = $Script:Theme.TextPrimary
$cboRegion.Location = New-Object System.Drawing.Point((S 652), (S 18))
$cboRegion.Size = New-Object System.Drawing.Size((S 142), (S 26))
$cboRegion.Anchor = 'Top,Right'
foreach ($rg in $Script:Regions) { [void]$cboRegion.Items.Add("$($rg.Name) ($($rg.Code))") }
$cboRegion.SelectedIndex = 0
$form.Controls.Add($cboRegion)

$btnLogin = New-Object ModernButton
$btnLogin.Text = '登录 Apple ID'
$btnLogin.Location = New-Object System.Drawing.Point((S 804), (S 15))
$btnLogin.Size = New-Object System.Drawing.Size((S 114), (S 30))
$btnLogin.Anchor = 'Top,Right'
$btnLogin.ApplyPreset('secondary', $Script:Theme.Canvas)
$form.Controls.Add($btnLogin)

$btnClearLogin = New-Object ModernButton
$btnClearLogin.Text = '清除登录'
$btnClearLogin.Location = New-Object System.Drawing.Point((S 926), (S 15))
$btnClearLogin.Size = New-Object System.Drawing.Size((S 98), (S 30))
$btnClearLogin.Anchor = 'Top,Right'
$btnClearLogin.ApplyPreset('danger', $Script:Theme.Canvas)
$form.Controls.Add($btnClearLogin)

# 2. 搜索卡片
$cardSearch = New-Object ModernCardPanel
$cardSearch.Location = New-Object System.Drawing.Point((S 16), (S 56))
$cardSearch.Size = New-Object System.Drawing.Size((S 1008), (S 58))
$cardSearch.Anchor = 'Top,Left,Right'
$cardSearch.OuterBackColor = $Script:Theme.Canvas
$form.Controls.Add($cardSearch)

$txtQueryHost = New-Object ModernInputHost
$txtQueryHost.Location = New-Object System.Drawing.Point((S 12), (S 11))
$txtQueryHost.Size = New-Object System.Drawing.Size((S 858), (S 36))
$txtQueryHost.Anchor = 'Top,Left,Right'
$txtQuery = New-Object System.Windows.Forms.TextBox
$txtQuery.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
$txtQuery.ForeColor = $Script:Theme.TextPrimary
$txtQueryHost.AttachTextBox($txtQuery)
$txtQuery.Add_HandleCreated({ [UiKit]::SetCueBanner($txtQuery, '粘贴 App Store 链接（自动识区）、输入 App ID 或应用名称，按回车查询…') })
$cardSearch.Controls.Add($txtQueryHost)

$btnQuery = New-Object ModernButton
$btnQuery.Text = '查询版本'
$btnQuery.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
$btnQuery.Location = New-Object System.Drawing.Point((S 880), (S 11))
$btnQuery.Size = New-Object System.Drawing.Size((S 116), (S 36))
$btnQuery.Anchor = 'Top,Right'
$btnQuery.ApplyPreset('primary', [System.Drawing.Color]::White)
$cardSearch.Controls.Add($btnQuery)

# 3. 应用信息卡片
$cardApp = New-Object ModernCardPanel
$cardApp.Location = New-Object System.Drawing.Point((S 16), (S 124))
$cardApp.Size = New-Object System.Drawing.Size((S 1008), (S 76))
$cardApp.Anchor = 'Top,Left,Right'
$cardApp.OuterBackColor = $Script:Theme.Canvas
$form.Controls.Add($cardApp)

$picAppIcon = New-Object System.Windows.Forms.PictureBox
$picAppIcon.Location = New-Object System.Drawing.Point((S 14), (S 12))
$picAppIcon.Size = New-Object System.Drawing.Size((S 52), (S 52))
$picAppIcon.SizeMode = 'StretchImage'
$picAppIcon.BackColor = [System.Drawing.Color]::White
$picAppIcon.Image = [UiKit]::CreatePlaceholderAppIcon((S 52))
$cardApp.Controls.Add($picAppIcon)

$lblAppTitle = New-Object System.Windows.Forms.Label
$lblAppTitle.Text = '尚未查询应用'
$lblAppTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10.5, [System.Drawing.FontStyle]::Bold)
$lblAppTitle.ForeColor = $Script:Theme.TextPrimary
$lblAppTitle.BackColor = [System.Drawing.Color]::White
$lblAppTitle.Location = New-Object System.Drawing.Point((S 78), (S 14))
$lblAppTitle.Size = New-Object System.Drawing.Size((S 676), (S 24))
$lblAppTitle.Anchor = 'Top,Left,Right'
$lblAppTitle.AutoEllipsis = $true
$cardApp.Controls.Add($lblAppTitle)

$lblAppMeta = New-Object System.Windows.Forms.Label
$lblAppMeta.Text = '输入应用链接、App ID 或名称并点击查询；支持一键获取全部历史版本号'
$lblAppMeta.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$lblAppMeta.ForeColor = $Script:Theme.TextMuted
$lblAppMeta.BackColor = [System.Drawing.Color]::White
$lblAppMeta.Location = New-Object System.Drawing.Point((S 78), (S 42))
$lblAppMeta.Size = New-Object System.Drawing.Size((S 676), (S 20))
$lblAppMeta.Anchor = 'Top,Left,Right'
$lblAppMeta.AutoEllipsis = $true
$cardApp.Controls.Add($lblAppMeta)

$btnRefreshVer = New-Object ModernButton
$btnRefreshVer.Text = '刷新版本号'
$btnRefreshVer.Location = New-Object System.Drawing.Point((S 764), (S 22))
$btnRefreshVer.Size = New-Object System.Drawing.Size((S 104), (S 32))
$btnRefreshVer.Anchor = 'Top,Right'
$btnRefreshVer.Enabled = $false
$btnRefreshVer.ApplyPreset('secondary', [System.Drawing.Color]::White)
$toolTip.SetToolTip($btnRefreshVer, '忽略 7 天本地缓存，重新向 App Store 查询全部版本号')
$cardApp.Controls.Add($btnRefreshVer)

$btnITunes = New-Object ModernButton
$btnITunes.Text = '在 iTunes 中打开'
$btnITunes.Location = New-Object System.Drawing.Point((S 876), (S 22))
$btnITunes.Size = New-Object System.Drawing.Size((S 120), (S 32))
$btnITunes.Anchor = 'Top,Right'
$btnITunes.Enabled = $false
$btnITunes.ApplyPreset('secondary', [System.Drawing.Color]::White)
$cardApp.Controls.Add($btnITunes)

# 4. 历史版本列表卡片
$cardVersions = New-Object ModernCardPanel
$cardVersions.Location = New-Object System.Drawing.Point((S 16), (S 210))
$cardVersions.Size = New-Object System.Drawing.Size((S 1008), (S 296))
$cardVersions.Anchor = 'Top,Left,Right'
$cardVersions.OuterBackColor = $Script:Theme.Canvas
$form.Controls.Add($cardVersions)

$lblVerTitle = New-Object System.Windows.Forms.Label
$lblVerTitle.Text = '历史版本'
$lblVerTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
$lblVerTitle.ForeColor = $Script:Theme.TextPrimary
$lblVerTitle.BackColor = [System.Drawing.Color]::White
$lblVerTitle.Location = New-Object System.Drawing.Point((S 14), (S 13))
$lblVerTitle.AutoSize = $true
$cardVersions.Controls.Add($lblVerTitle)

$lblVerCount = New-Object System.Windows.Forms.Label
$lblVerCount.Text = '暂无版本数据'
$lblVerCount.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$lblVerCount.ForeColor = $Script:Theme.TextMuted
$lblVerCount.BackColor = [System.Drawing.Color]::White
$lblVerCount.Location = New-Object System.Drawing.Point((S 88), (S 15))
$lblVerCount.AutoSize = $true
$cardVersions.Controls.Add($lblVerCount)

$txtFilterHost = New-Object ModernInputHost
$txtFilterHost.Location = New-Object System.Drawing.Point((S 718), (S 8))
$txtFilterHost.Size = New-Object System.Drawing.Size((S 246), (S 28))
$txtFilterHost.Anchor = 'Top,Right'
$txtFilter = New-Object System.Windows.Forms.TextBox
$txtFilter.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$txtFilter.ForeColor = $Script:Theme.TextPrimary
$txtFilterHost.AttachTextBox($txtFilter)
$txtFilter.Add_HandleCreated({ [UiKit]::SetCueBanner($txtFilter, '筛选版本号 / External ID / 更新说明…') })
$cardVersions.Controls.Add($txtFilterHost)

$btnClearFilter = New-Object ModernButton
$btnClearFilter.Text = '×'
$btnClearFilter.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
$btnClearFilter.Location = New-Object System.Drawing.Point((S 970), (S 8))
$btnClearFilter.Size = New-Object System.Drawing.Size((S 26), (S 28))
$btnClearFilter.Anchor = 'Top,Right'
$btnClearFilter.ApplyPreset('secondary', [System.Drawing.Color]::White)
$toolTip.SetToolTip($btnClearFilter, '清空筛选条件')
$cardVersions.Controls.Add($btnClearFilter)

$pnlVerDiv = New-Object System.Windows.Forms.Panel
$pnlVerDiv.Location = New-Object System.Drawing.Point((S 1), (S 43))
$pnlVerDiv.Size = New-Object System.Drawing.Size((S 1006), 1)
$pnlVerDiv.BackColor = $Script:Theme.Border
$pnlVerDiv.Anchor = 'Top,Left,Right'
$cardVersions.Controls.Add($pnlVerDiv)

$lvVersions = New-Object ModernListView
$lvVersions.Location = New-Object System.Drawing.Point((S 10), (S 47))
$lvVersions.Size = New-Object System.Drawing.Size((S 988), (S 239))
$lvVersions.Anchor = 'Top,Bottom,Left,Right'
$lvVersions.View = [System.Windows.Forms.View]::Details
$lvVersions.FullRowSelect = $true
$lvVersions.MultiSelect = $false
$lvVersions.HideSelection = $false
$lvVersions.BackColor = [System.Drawing.Color]::White
$lvVersions.ForeColor = $Script:Theme.TextPrimary
$lvVersions.SetRowHeight((S 28))
$colVer   = $lvVersions.Columns.Add('版本号', (S 155))
$colDate  = $lvVersions.Columns.Add('发布日期', (S 106))
$colExt   = $lvVersions.Columns.Add('External ID', (S 120))
$colNotes = $lvVersions.Columns.Add('更新说明', (S 580))
$cardVersions.Controls.Add($lvVersions)

# 版本列表右键菜单
$ctxVer = New-Object System.Windows.Forms.ContextMenuStrip
$miDown = $ctxVer.Items.Add('下载此版本')
$miDown.Add_Click({ try { Start-Download } catch { Log "出错：$($_.Exception.Message)" } })
$miNotes = $ctxVer.Items.Add('查看完整更新说明')
$miNotes.Add_Click({
    if ($lvVersions.SelectedItems.Count -gt 0) { Show-ReleaseNotesDialog $lvVersions.SelectedItems[0].Tag }
})
[void]$ctxVer.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miCopyVer = $ctxVer.Items.Add('复制版本号')
$miCopyVer.Add_Click({
    if ($lvVersions.SelectedItems.Count -gt 0) {
        [System.Windows.Forms.Clipboard]::SetText($lvVersions.SelectedItems[0].Tag.Version)
        $lblStatus.Text = "已复制版本号：$($lvVersions.SelectedItems[0].Tag.Version)"
    }
})
$miCopyExt = $ctxVer.Items.Add('复制 External ID')
$miCopyExt.Add_Click({
    if ($lvVersions.SelectedItems.Count -gt 0) {
        [System.Windows.Forms.Clipboard]::SetText($lvVersions.SelectedItems[0].Tag.Ext)
        $lblStatus.Text = "已复制 External ID：$($lvVersions.SelectedItems[0].Tag.Ext)"
    }
})
$lvVersions.ContextMenuStrip = $ctxVer

# 5. 操作与状态条（由 ApplyVerticalLayout 统一管理纵向位置，支持拖动调整日志高度）
$Script:ActionsH   = S 68
$Script:SplitterH  = S 10
$Script:VerMinH    = S 128
$Script:LogMinH    = S 80
$Script:LogHeight  = S 134
$Script:DraggingLog = $false
$Script:DragStartY  = 0
$Script:DragStartLogH = 0

$pnlActions = New-Object System.Windows.Forms.Panel
$pnlActions.Location = New-Object System.Drawing.Point((S 16), (S 514))
$pnlActions.Size = New-Object System.Drawing.Size((S 1008), $Script:ActionsH)
$pnlActions.Anchor = 'Top,Left,Right'
$pnlActions.BackColor = $Script:Theme.Canvas
$form.Controls.Add($pnlActions)

$btnDownload = New-Object ModernButton
$btnDownload.Text = '下载所选版本'
$btnDownload.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
$btnDownload.Location = New-Object System.Drawing.Point(0, 0)
$btnDownload.Size = New-Object System.Drawing.Size((S 138), (S 34))
$btnDownload.ApplyPreset('primary', $Script:Theme.Canvas)
$pnlActions.Controls.Add($btnDownload)

$btnDownloaded = New-Object ModernButton
$btnDownloaded.Text = '已下载 IPA 处理…'
$btnDownloaded.Location = New-Object System.Drawing.Point((S 148), 0)
$btnDownloaded.Size = New-Object System.Drawing.Size((S 144), (S 34))
$btnDownloaded.ApplyPreset('secondary', $Script:Theme.Canvas)
$pnlActions.Controls.Add($btnDownloaded)

$btnOpen = New-Object ModernButton
$btnOpen.Text = '打开下载目录'
$btnOpen.Location = New-Object System.Drawing.Point((S 302), 0)
$btnOpen.Size = New-Object System.Drawing.Size((S 118), (S 34))
$btnOpen.ApplyPreset('secondary', $Script:Theme.Canvas)
$pnlActions.Controls.Add($btnOpen)

$lblWorkers = New-Object System.Windows.Forms.Label
$lblWorkers.Text = '查询并发'
$lblWorkers.ForeColor = $Script:Theme.TextMuted
$lblWorkers.BackColor = $Script:Theme.Canvas
$lblWorkers.Location = New-Object System.Drawing.Point((S 566), (S 9))
$lblWorkers.AutoSize = $true
$lblWorkers.Anchor = 'Top,Right'
$pnlActions.Controls.Add($lblWorkers)

$cboWorkers = New-Object System.Windows.Forms.ComboBox
$cboWorkers.DropDownStyle = 'DropDownList'
$cboWorkers.FlatStyle = 'Flat'
$cboWorkers.BackColor = [System.Drawing.Color]::White
$cboWorkers.ForeColor = $Script:Theme.TextPrimary
$cboWorkers.Location = New-Object System.Drawing.Point((S 628), (S 5))
$cboWorkers.Size = New-Object System.Drawing.Size((S 124), (S 26))
$cboWorkers.Anchor = 'Top,Right'
[void]$cboWorkers.Items.Add('2路 (省资源)')
[void]$cboWorkers.Items.Add('4路 (平衡)')
[void]$cboWorkers.Items.Add('8路 (快速)')
$cboWorkers.SelectedIndex = 0
$toolTip.SetToolTip($cboWorkers, '控制首次查询全部版本号的并发路数：2路最省 CPU/内存，8路最快但占用更高')
$pnlActions.Controls.Add($cboWorkers)

$chkProxy = New-Object System.Windows.Forms.CheckBox
$chkProxy.Text = '使用系统代理'
$chkProxy.ForeColor = $Script:Theme.TextPrimary
$chkProxy.BackColor = $Script:Theme.Canvas
$chkProxy.Location = New-Object System.Drawing.Point((S 792), (S 8))
$chkProxy.AutoSize = $true
$chkProxy.Checked = $true
$chkProxy.Anchor = 'Top,Right'
$pnlActions.Controls.Add($chkProxy)

$btnToggleLog = New-Object ModernButton
$btnToggleLog.Text = '收起日志'
$btnToggleLog.Location = New-Object System.Drawing.Point((S 916), (S 2))
$btnToggleLog.Size = New-Object System.Drawing.Size((S 92), (S 30))
$btnToggleLog.Anchor = 'Top,Right'
$btnToggleLog.ApplyPreset('secondary', $Script:Theme.Canvas)
$pnlActions.Controls.Add($btnToggleLog)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = '就绪'
$lblStatus.ForeColor = $Script:Theme.TextMuted
$lblStatus.BackColor = $Script:Theme.Canvas
$lblStatus.Location = New-Object System.Drawing.Point((S 2), (S 44))
$lblStatus.Size = New-Object System.Drawing.Size((S 690), (S 22))
$lblStatus.Anchor = 'Top,Left,Right'
$lblStatus.AutoEllipsis = $true
$pnlActions.Controls.Add($lblStatus)

$progBar = New-Object ModernProgressBar
$progBar.Location = New-Object System.Drawing.Point((S 704), (S 50))
$progBar.Size = New-Object System.Drawing.Size((S 212), (S 8))
$progBar.Anchor = 'Top,Right'
$progBar.OuterBackColor = $Script:Theme.Canvas
$progBar.Visible = $false
$pnlActions.Controls.Add($progBar)

$btnCancelOp = New-Object ModernButton
$btnCancelOp.Text = '取消'
$btnCancelOp.Location = New-Object System.Drawing.Point((S 924), (S 40))
$btnCancelOp.Size = New-Object System.Drawing.Size((S 84), (S 26))
$btnCancelOp.Anchor = 'Top,Right'
$btnCancelOp.ApplyPreset('danger', $Script:Theme.Canvas)
$btnCancelOp.Visible = $false
$pnlActions.Controls.Add($btnCancelOp)

# 5.5 可拖动分割条（上下拖动调整版本列表与运行日志高度）
$splitterLog = New-Object ModernSplitterBar
$splitterLog.Location = New-Object System.Drawing.Point((S 16), (S 582))
$splitterLog.Size = New-Object System.Drawing.Size((S 1008), $Script:SplitterH)
$splitterLog.Anchor = 'Top,Left,Right'
$splitterLog.OuterBackColor = $Script:Theme.Canvas
$toolTip.SetToolTip($splitterLog, '上下拖动可调整「运行日志」与「历史版本」的高度')
$form.Controls.Add($splitterLog)

# 6. 深色运行日志卡片（可拖动高度 / 可折叠）
$cardLog = New-Object ModernCardPanel
$cardLog.Location = New-Object System.Drawing.Point((S 16), (S 592))
$cardLog.Size = New-Object System.Drawing.Size((S 1008), $Script:LogHeight)
$cardLog.Anchor = 'Top,Left,Right'
$cardLog.FillColor = $Script:Theme.LogBg
$cardLog.BorderColor = $Script:Theme.LogBorder
$cardLog.OuterBackColor = $Script:Theme.Canvas
$cardLog.BackColor = $Script:Theme.Canvas
$form.Controls.Add($cardLog)

$lblLogTitle = New-Object System.Windows.Forms.Label
$lblLogTitle.Text = '运行日志'
$lblLogTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.3, [System.Drawing.FontStyle]::Bold)
$lblLogTitle.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
$lblLogTitle.BackColor = $Script:Theme.LogBg
$lblLogTitle.Location = New-Object System.Drawing.Point((S 12), (S 7))
$lblLogTitle.AutoSize = $true
$cardLog.Controls.Add($lblLogTitle)

$btnCopyLog = New-Object ModernButton
$btnCopyLog.Text = '复制'
$btnCopyLog.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8)
$btnCopyLog.Location = New-Object System.Drawing.Point((S 886), (S 5))
$btnCopyLog.Size = New-Object System.Drawing.Size((S 52), (S 22))
$btnCopyLog.Anchor = 'Top,Right'
$btnCopyLog.ApplyPreset('darkghost', $Script:Theme.LogBg)
$cardLog.Controls.Add($btnCopyLog)

$btnClearLog = New-Object ModernButton
$btnClearLog.Text = '清空'
$btnClearLog.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8)
$btnClearLog.Location = New-Object System.Drawing.Point((S 944), (S 5))
$btnClearLog.Size = New-Object System.Drawing.Size((S 52), (S 22))
$btnClearLog.Anchor = 'Top,Right'
$btnClearLog.ApplyPreset('darkghost', $Script:Theme.LogBg)
$cardLog.Controls.Add($btnClearLog)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location = New-Object System.Drawing.Point((S 12), (S 30))
$txtLog.Size = New-Object System.Drawing.Size((S 984), (S 96))
$txtLog.Anchor = 'Top,Bottom,Left,Right'
$txtLog.Multiline = $true
$txtLog.ReadOnly = $true
$txtLog.ScrollBars = 'Vertical'
$txtLog.BorderStyle = 'None'
$txtLog.BackColor = $Script:Theme.LogBg
$txtLog.ForeColor = $Script:Theme.LogFg
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$txtLog.Add_HandleCreated({ [UiKit]::ApplyDarkScrollbar($txtLog.Handle) })
$cardLog.Controls.Add($txtLog)

# ---------------------------------------------------------------- 动态布局与事件绑定

$ApplyVerticalLayout = {
    $padBottom = S 14
    $verTop = $cardVersions.Top
    $totalAvail = $form.ClientSize.Height - $verTop - $padBottom
    $w = $cardVersions.Width
    if ($Script:LogExpanded) {
        $gapAboveActions = S 8
        $maxLog = $totalAvail - $Script:VerMinH - $gapAboveActions - $Script:ActionsH - $Script:SplitterH
        if ($maxLog -lt $Script:LogMinH) { $maxLog = $Script:LogMinH }
        $logH = [Math]::Max($Script:LogMinH, [Math]::Min($Script:LogHeight, $maxLog))
        $verH = $totalAvail - $logH - $Script:SplitterH - $Script:ActionsH - $gapAboveActions
        if ($verH -lt (S 80)) { $verH = S 80 }

        $cardVersions.Height = $verH
        $pnlActions.Top = $verTop + $verH + $gapAboveActions
        $pnlActions.Width = $w
        $splitterLog.Visible = $true
        $splitterLog.Top = $pnlActions.Bottom
        $splitterLog.Width = $w
        $cardLog.Visible = $true
        $cardLog.Top = $splitterLog.Bottom
        $cardLog.Height = $logH
        $cardLog.Width = $w
    } else {
        $gapAboveActions = S 8
        $splitterLog.Visible = $false
        $cardLog.Visible = $false
        $verH = $totalAvail - $Script:ActionsH - $gapAboveActions
        if ($verH -lt (S 80)) { $verH = S 80 }
        $cardVersions.Height = $verH
        $pnlActions.Top = $verTop + $verH + $gapAboveActions
        $pnlActions.Width = $w
    }
}

$SyncLayout = {
    & $ApplyVerticalLayout
    # 账号状态胶囊自适应宽度，避免与右侧区域下拉框重叠
    $avail = $lblRegion.Left - $pillAccount.Left - (S 14)
    if ($avail -gt (S 90)) { $pillAccount.Width = [Math]::Min((S 340), $avail) }
    # 版本列表最后一列自动填满剩余宽度
    $used = $colVer.Width + $colDate.Width + $colExt.Width + (S 4)
    $rem = $lvVersions.ClientSize.Width - $used
    if ($rem -gt (S 180)) { $colNotes.Width = $rem }
}
$form.Add_Resize($SyncLayout)

$splitterLog.Add_MouseDown({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left -and $Script:LogExpanded) {
        $Script:DraggingLog = $true
        $Script:DragStartY = [System.Windows.Forms.Control]::MousePosition.Y
        $Script:DragStartLogH = $cardLog.Height
        $splitterLog.IsDragging = $true
        $splitterLog.Capture = $true
        $splitterLog.Invalidate()
    }
})
$splitterLog.Add_MouseMove({
    if ($Script:DraggingLog) {
        $dy = $Script:DragStartY - [System.Windows.Forms.Control]::MousePosition.Y
        $Script:LogHeight = $Script:DragStartLogH + $dy
        & $ApplyVerticalLayout
        $form.Update()
    }
})
$splitterLog.Add_MouseUp({
    if ($Script:DraggingLog) {
        $Script:DraggingLog = $false
        $Script:LogHeight = $cardLog.Height
        $splitterLog.IsDragging = $false
        $splitterLog.Capture = $false
        $splitterLog.Invalidate()
    }
})

$RunQueryAction = {
    param([bool]$ForceRefresh = $false)
    if ($Script:IsBusy) { return }
    try {
        if ($ForceRefresh -and $Script:CurrentApp) {
            Set-Busy $true
            $lblStatus.Text = '正在强制刷新版本号…'
            if (-not (Ensure-Account)) { $lblStatus.Text = '未登录'; return }
            Load-Versions -AppId $Script:CurrentApp.Id -ForceRefresh $true
            return
        }
        $q = $txtQuery.Text.Trim()
        if (-not $q) {
            [System.Windows.Forms.MessageBox]::Show('请输入 App Store 链接、App ID 或应用名称。', '提示', 'OK', 'Information') | Out-Null
            $txtQuery.Focus()
            return
        }
        Set-Busy $true
        $lblStatus.Text = '正在解析应用…'
        $appId = Resolve-AppId $q
        if (-not $appId) { $lblStatus.Text = '未找到应用'; return }
        if (-not (Ensure-Account)) { $lblStatus.Text = '未登录'; return }
        Load-Versions -AppId $appId -ForceRefresh $false
    } catch {
        Log "出错：$($_.Exception.Message)"
        $lblStatus.Text = '出错'
    } finally {
        Set-Busy $false
    }
}

$btnQuery.Add_Click({ & $RunQueryAction $false })
$btnRefreshVer.Add_Click({ & $RunQueryAction $true })

$txtQuery.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        $e.SuppressKeyPress = $true
        & $RunQueryAction $false
    }
})

$txtFilter.Add_TextChanged({ Render-VersionList })
$btnClearFilter.Add_Click({ $txtFilter.Text = ''; $txtFilter.Focus() })

$btnDownload.Add_Click({ try { Start-Download } catch { Log "出错：$($_.Exception.Message)" } })
$lvVersions.Add_DoubleClick({ try { Start-Download } catch { Log "出错：$($_.Exception.Message)" } })

$btnOpen.Add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:DownloadDir })
$btnDownloaded.Add_Click({ Show-DownloadedDialog })

$btnITunes.Add_Click({
    if (-not $Script:CurrentApp) { [System.Windows.Forms.MessageBox]::Show('请先查询应用。', '提示', 'OK', 'Information') | Out-Null; return }
    $exe = 'C:\Program Files\iTunes\iTunes.exe'
    if (-not (Test-Path -LiteralPath $exe)) { $exe = 'C:\Program Files (x86)\iTunes\iTunes.exe' }
    if (-not (Test-Path -LiteralPath $exe)) { [System.Windows.Forms.MessageBox]::Show('没有找到 iTunes 12.6.5.3。', '提示', 'OK', 'Information') | Out-Null; return }
    Start-Process -FilePath $exe -ArgumentList "itms://itunes.apple.com/app/id$($Script:CurrentApp.Id)"
})

$btnLogin.Add_Click({
    if ($Script:IsBusy) { return }
    try {
        if (@($Script:AccountStore.Accounts).Count -gt 0) { Show-AccountsDialog }
        else { [void](Show-LoginDialog -DialogTitle '登录 Apple ID') }
    } catch { Log "出错：$($_.Exception.Message)" }
})
$pillAccount.Add_Click({
    if ($Script:IsBusy) { return }
    try { Show-AccountQuickMenu } catch { Log "出错：$($_.Exception.Message)" }
})

$btnClearLogin.Add_Click({
    if ($Script:IsBusy) { return }
    try { Clear-LoginInfo } catch { Log "出错：$($_.Exception.Message)" }
})

$btnCancelOp.Add_Click({
    $Script:CancelReq = $true
    $btnCancelOp.Enabled = $false
    $lblStatus.Text = '正在取消当前操作…'
})

$btnToggleLog.Add_Click({
    if ($Script:LogExpanded) {
        $Script:LogHeight = $cardLog.Height
        $Script:LogExpanded = $false
        $btnToggleLog.Text = '展开日志'
    } else {
        $Script:LogExpanded = $true
        $btnToggleLog.Text = '收起日志'
    }
    & $ApplyVerticalLayout
})

$btnCopyLog.Add_Click({
    if ($txtLog.Text) {
        [System.Windows.Forms.Clipboard]::SetText($txtLog.Text)
        $lblStatus.Text = '已复制运行日志到剪贴板'
    }
})
$btnClearLog.Add_Click({ $txtLog.Clear() })

$cboRegion.Add_SelectedIndexChanged({
    $i = $cboRegion.SelectedIndex
    if ($i -ge 0 -and $i -lt $Script:Regions.Count) {
        $Script:Region = $Script:Regions[$i]
        if (-not $Script:SuppressRegionSave) {
            Log "查询区域切换为：$($Script:Region.Name)（$($Script:Region.Code)）"
            $curAcc = Get-ActiveAccount
            if ($curAcc -and $curAcc.regionCode -ne $Script:Region.Code) {
                $curAcc.regionCode = $Script:Region.Code
                Save-AccountStore
                Update-AccountBadge -Email $curAcc.email -RegionCode $curAcc.regionCode
            }
        }
    }
})

$chkProxy.Add_CheckedChanged({ $Script:UseProxy = $chkProxy.Checked })

$cboWorkers.Add_SelectedIndexChanged({
    $map = @(2, 4, 8)
    $i = $cboWorkers.SelectedIndex
    if ($i -ge 0 -and $i -lt $map.Count) {
        $Script:VersionWorkers = $map[$i]
        Log "查询版本号并发已设为：$($Script:VersionWorkers) 路"
    }
})

$form.Add_FormClosing({
    if ($Script:ActiveProc -and -not $Script:ActiveProc.HasExited) {
        $Script:CancelReq = $true
        try { $Script:ActiveProc.Kill() } catch { }
    }
})

$form.Add_Shown({
    & $SyncLayout
    $Script:Pass = Get-KeychainPassphrase
    $Script:UseProxy = $chkProxy.Checked
    Initialize-Accounts
    Log "就绪。ipatool：$Script:Ipatool"
    Log '提示：点击顶部账号胶囊可一键秒切多区 Apple ID；粘贴 App Store 链接可自动识别区域。'
    $txtQuery.Focus()
})

[void]$form.ShowDialog()
