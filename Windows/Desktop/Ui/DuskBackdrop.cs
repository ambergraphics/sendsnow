using System.Windows;
using System.Windows.Media;

namespace SendSnow.Desktop.Ui;

// The Mac app's four dusk palettes. WPF retains this static drawing between
// page changes, including while typing, receiving mail or dragging the slider.
public sealed class DuskBackdrop : FrameworkElement
{
    private static Color Rgb(int rgb, byte alpha = 255) =>
        Color.FromArgb(alpha, (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);

    private int _sky = 0x311632, _glow = 0xDA4373, _sun = 0xFFAD8C, _pool = 0xAD4176;
    private double _bend = -82;

    public void ShowPage(string page)
    {
        (_sky, _glow, _sun, _pool, _bend) = page switch
        {
            "Friends" => (0x201638, 0xAB4886, 0xFF935F, 0x6E56DD, 70d),
            "Inbox" => (0x241937, 0x8B509B, 0xFFA480, 0x684CB5, -46d),
            "Snowfall" => (0x241733, 0xD84960, 0xFFB36C, 0x7555CC, 0d),
            "Maple" => (0x38152C, 0xC85B61, 0xFFC981, 0x994978, -40d),
            _ => (0x311632, 0xDA4373, 0xFFAD8C, 0xAD4176, -82d)
        };
        InvalidateVisual();
    }

    protected override void OnRender(DrawingContext dc)
    {
        var box = new Rect(0, 0, 944, 608);
        dc.PushTransform(new ScaleTransform(ActualWidth / box.Width, ActualHeight / box.Height));
        dc.DrawRectangle(new SolidColorBrush(Rgb(_sky)), null, box);
        void Light(int color, double x, double y, double radius, byte strength)
        {
            var light = new RadialGradientBrush(Rgb(color, strength), Rgb(color, 0))
            {
                MappingMode = BrushMappingMode.Absolute,
                Center = new Point(x, y), GradientOrigin = new Point(x, y),
                RadiusX = radius, RadiusY = radius
            };
            dc.DrawRectangle(light, null, box);
        }
        // Keep a dark edge behind the controls, even in a short window.
        Light(_pool, 70, 635, 555, 209);
        Light(_glow, 350, 124 + _bend, 460, 225);
        Light(_glow, 970, -30, 368, 92);
        Light(_pool, 880, 660, 380, 99);
        Light(_sun, 337 + _bend * .6, 236, 265, 252);
        Light(_sun, 552, 47, 237, 56);
        var thread = new LinearGradientBrush
        {
            StartPoint = new Point(0, 0), EndPoint = new Point(1, 0),
            GradientStops =
            {
                new GradientStop(Rgb(_sun, 0), 0), new GradientStop(Rgb(_sun, 170), .23),
                new GradientStop(Rgb(0xFFFFFF, 160), .42), new GradientStop(Rgb(_sun, 0), .88)
            }
        };
        for (int i = 0; i < 3; i++)
        {
            var line = new Pen(thread, i == 0 ? 1.15 : .65);
            dc.PushOpacity(i == 0 ? .8 : .4);
            var upper = new PathFigure { StartPoint = new Point(-60, 412 - 87 * i) };
            upper.Segments.Add(new BezierSegment(new Point(205, 504 - 25 * i),
                new Point(249, 232 + _bend + 28 * i), new Point(444, 126 + _bend + 16 * i), true));
            upper.Segments.Add(new BezierSegment(new Point(625, 29 + _bend - 3 * i),
                new Point(740, 150 + 21 * i), new Point(1010, -56 - 78 * i), true));
            var lower = new PathFigure { StartPoint = new Point(-10, 520 + 36 * i) };
            lower.Segments.Add(new BezierSegment(new Point(380 + _bend, 240 + 68 * i),
                new Point(505, 779 - 18 * i), new Point(1010, 469 + 57 * i), true));
            if (i == 0)
            {
                lower.Segments.Add(new LineSegment(new Point(1010, 700), false));
                lower.Segments.Add(new LineSegment(new Point(-10, 700), false));
            }
            dc.DrawGeometry(null, line, new PathGeometry(new[] { upper }));
            dc.DrawGeometry(i == 0 ? new LinearGradientBrush(Rgb(_pool, 116), Rgb(_sky, 208), 90) : null,
                line, new PathGeometry(new[] { lower }));
            dc.Pop();
        }
        Light(_glow, 506, 642, 255, 115);
        var flare = Geometry.Parse("M0,-6 Q0,0 4,0 Q0,0 0,6 Q0,0 -4,0 Q0,0 0,-6 Z");
        foreach (var (x, y) in new[] { (225, 158), (486, 106), (528, 390), (281, 468) })
        {
            dc.PushTransform(new TranslateTransform(x, y + _bend * .25));
            dc.DrawGeometry(new SolidColorBrush(Rgb(0xFFE8CC, 210)), null, flare);
            dc.Pop();
        }
        dc.Pop();
    }
}
