using System;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;

namespace SendSnow.Desktop;

// Small, one-shot stage. All coordinates here are DIPs in the active display's
// work area. In particular a 4K monitor doesn't need a 4K animation surface.
internal sealed class SnowMail : Canvas
{
    const double Flight = .64;
    static readonly DependencyProperty Elapsed = DependencyProperty.Register(
        "Elapsed", typeof(double), typeof(SnowMail),
        new FrameworkPropertyMetadata(0d, FrameworkPropertyMetadataOptions.AffectsRender));

    static readonly BitmapImage Ball = Art("Studio/Love");
    static readonly BitmapImage Maple = Art("Pets/Maple");
    static readonly BitmapImage Letter = Art("Navigation/Letter");
    static readonly Brush Powder = new SolidColorBrush(Color.FromArgb(195, 207, 231, 255));

    public Rect Bounds { get; }
    public double Lifetime { get; }
    readonly bool arriving, motion;
    readonly Point start, end;
    readonly double rise;

    SnowMail(Rect bounds, Point from, Point to, bool arrival, double lifetime)
    {
        Bounds = bounds;
        Lifetime = lifetime;
        start = from;
        end = to;
        arriving = arrival;
        motion = SystemParameters.ClientAreaAnimation;
        rise = Math.Clamp(Math.Min(start.Y, end.Y) - 36, 0, 94);
        if (!motion) return;
        var duration = Flight + (arrival ? .8 : 0);
        BeginAnimation(Elapsed, new DoubleAnimation(0, duration, TimeSpan.FromSeconds(duration)));
    }

    public static SnowMail Departure(Size area, Point cursor)
    {
        var w = Math.Min(570, area.Width);
        var h = Math.Min(340, area.Height);
        bool right = cursor.X <= area.Width * .5;
        var left = Math.Clamp(cursor.X - (right ? .14 : .86) * w, 0, area.Width - w);
        var top = Math.Clamp(cursor.Y - h + 62, 0, area.Height - h);
        var from = new Point(cursor.X - left, cursor.Y - top);
        var to = new Point(right ? w - 24 : 24, Math.Max(48, from.Y - 86));
        return new SnowMail(new Rect(left, top, w, h), from, to, false, Flight + .04);
    }

    public static SnowMail Arrival(Size area, string sender, string text, bool maple)
    {
        double width = Math.Min(390, Math.Max(1, area.Width - 44));
        var card = LetterCard(width, sender, text, maple);
        card.Measure(new Size(width, area.Height));
        double height = Math.Min(card.DesiredSize.Height, Math.Max(1, area.Height - 44));
        card.Height = height;

        double w = Math.Min(510, area.Width);
        double h = Math.Min(height + 250, area.Height);
        var bounds = new Rect(area.Width - w, area.Height - h, w, h);
        double x = w - width - 22;
        double y = h - height - Math.Min(72, (h - height) / 2);
        var target = new Point(x + width / 2, y + height / 2);
        double read = 4 + Math.Min(120, new StringInfo(text).LengthInTextElements) / 17d;
        double delay = SystemParameters.ClientAreaAnimation ? Flight : 0;
        var mail = new SnowMail(bounds, new Point(w + 36, target.Y - 50), target, true, delay + read + .25);
        SetLeft(card, x);
        SetTop(card, y);
        mail.Children.Add(card);
        if (mail.motion)
        {
            card.Opacity = 0;
            card.RenderTransformOrigin = new Point(.5, .5);
            var scale = new ScaleTransform();
            card.RenderTransform = scale;
            var open = new DoubleAnimation(.91, 1, TimeSpan.FromSeconds(.26))
            {
                BeginTime = TimeSpan.FromSeconds(delay),
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }
            };
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, open);
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, open);
            card.BeginAnimation(OpacityProperty, new DoubleAnimationUsingKeyFrames
            {
                KeyFrames =
                {
                    new DiscreteDoubleKeyFrame(0, TimeSpan.Zero),
                    new LinearDoubleKeyFrame(0, TimeSpan.FromSeconds(delay)),
                    new LinearDoubleKeyFrame(1, TimeSpan.FromSeconds(delay + .16)),
                    new LinearDoubleKeyFrame(1, TimeSpan.FromSeconds(delay + read)),
                    new LinearDoubleKeyFrame(0, TimeSpan.FromSeconds(mail.Lifetime))
                }
            });
        }
        return mail;
    }

    static BitmapImage Art(string path)
    {
        var image = new BitmapImage();
        image.BeginInit();
        image.UriSource = new Uri($"pack://application:,,,/Assets/{path}.png");
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.DecodePixelWidth = 180;
        image.EndInit();
        image.Freeze();
        return image;
    }

    static Border LetterCard(double width, string sender, string text, bool maple)
    {
        var body = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        body.Children.Add(new TextBlock
        {
            Text = $"From {sender}", Foreground = new SolidColorBrush(Color.FromRgb(255, 215, 164)),
            FontWeight = FontWeights.SemiBold, FontSize = 13, TextTrimming = TextTrimming.CharacterEllipsis
        });
        body.Children.Add(new TextBlock
        {
            Text = string.IsNullOrWhiteSpace(text) ? "A snowball for you!" : text,
            TextWrapping = TextWrapping.Wrap, Foreground = Brushes.White,
            FontWeight = FontWeights.Medium, FontSize = 16, Margin = new Thickness(0, 5, 0, 0)
        });
        var content = new DockPanel();
        if (width >= 260)
        {
            content.Children.Add(new Image
            {
                Source = maple ? Maple : Letter, Width = maple ? 64 : 48,
                Margin = new Thickness(0, 0, 14, 0), VerticalAlignment = VerticalAlignment.Center
            });
        }
        content.Children.Add(body);
        var card = new Border
        {
            Width = width, MinHeight = 84, Child = content, CornerRadius = new CornerRadius(22),
            Padding = new Thickness(14, 13, 19, 13),
            BorderBrush = new SolidColorBrush(Color.FromArgb(124, 255, 239, 230)),
            BorderThickness = new Thickness(1),
            Background = new LinearGradientBrush(new GradientStopCollection
            {
                new(Color.FromRgb(130, 48, 58), 0),
                new(Color.FromRgb(61, 31, 54), .53),
                new(Color.FromRgb(90, 40, 67), 1)
            }, new Point(0, 0), new Point(1, .6)),
            Effect = new DropShadowEffect { BlurRadius = 16, ShadowDepth = 4, Opacity = .23 }
        };
        return card;
    }

    Point Arc(double t) => new(start.X + (end.X - start.X) * t,
        start.Y + (end.Y - start.Y) * t - 4 * rise * t * (1 - t));

    protected override void OnRender(DrawingContext dc)
    {
        if (!motion) return;
        double seconds = (double)GetValue(Elapsed);
        if (seconds < Flight)
        {
            double t = seconds / Flight;
            var center = Arc(t);
            double radius = arriving ? 24 + 8 * t : 32 - 18 * t;
            if (!arriving) dc.PushOpacity(Math.Min(1, 7 * (1 - t)));
            for (int i = 1; i <= 12 && i * .015 < t; i++)
            {
                var point = Arc(t - i * .015);
                point.Y += Math.Sin(i * 5) * 6;
                double r = (13 - i) * .32;
                dc.DrawEllipse(i % 2 == 0 ? Powder : Brushes.White, null, point, r, r);
            }
            double spin = (t - 1) * 330 * Math.Sign(end.X - start.X);
            dc.PushTransform(new RotateTransform(spin, center.X, center.Y));
            dc.DrawImage(Ball, new Rect(center.X - radius, center.Y - radius, radius * 2, radius * 2));
            dc.Pop();
            if (!arriving) dc.Pop();
            return;
        }
        if (!arriving || seconds >= Flight + .8) return;

        // A single impact. Scatter powder with individual velocities; the
        // original snowball never rebounds into the user's workspace.
        var dt = seconds - Flight;
        dc.PushOpacity(Math.Min(1, (.8 - dt) * 3));
        for (int i = 0; i < 38; i++)
        {
            double angle = i * 2.4;
            double speed = 180 + i * 67 % 230;
            double r = (2 + i % 4) * (1 - dt);
            var point = new Point(end.X + Math.Cos(angle) * speed * dt,
                end.Y + (Math.Sin(angle) * speed - 110) * dt + 423 * dt * dt);
            dc.DrawEllipse(i % 3 == 0 ? Powder : Brushes.White, null, point, r, r);
        }
        dc.Pop();
    }
}
