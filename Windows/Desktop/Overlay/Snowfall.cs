using System;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace SendSnow.Desktop;

// Retained drawings with independent animation clocks. No per-frame layout,
// polling, window enumeration or managed drawing in the ambient path.
internal sealed class Snowfall : FrameworkElement
{
    readonly VisualCollection flakes;
    int intensity, budget, fps;
    bool lowPower;

    public Snowfall()
    {
        flakes = new VisualCollection(this);
        SizeChanged += (_, _) => { Trim(0); UpdateFlakes(); };
    }

    protected override int VisualChildrenCount => flakes.Count;
    protected override Visual GetVisualChild(int index) => flakes[index];

    public void Configure(int percent, int limit, bool useLowPower)
    {
        if (intensity == percent && budget == limit && lowPower == useLowPower) return;
        intensity = percent;
        budget = limit;
        lowPower = useLowPower;
        UpdateFlakes();
    }

    void UpdateFlakes()
    {
        if (intensity == 0) { Trim(0); return; }
        if (ActualWidth <= 0 || ActualHeight <= 0) return;
        double area = ActualWidth * ActualHeight;
        double scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
        bool software = (RenderCapability.Tier >> 16) == 0;
        int nextFps = software || lowPower ? 12 : area * scale * scale > 5_000_000 ? 18 : 24;
        if (fps != nextFps)
        {
            fps = nextFps;
            Trim(0);
        }
        var count = Math.Clamp((int)(area / 23_000), 24, software ? 36 : 80);
        var target = Math.Max(1, Math.Min(count, budget) * intensity / 100);
        Trim(target);
        while (flakes.Count < target) AddFlake(fps);
    }

    void Trim(int limit)
    {
        while (flakes.Count > limit)
        {
            int index = flakes.Count - 1;
            var drift = (TranslateTransform)((DrawingVisual)flakes[index]).Transform;
            drift.BeginAnimation(TranslateTransform.XProperty, null);
            drift.BeginAnimation(TranslateTransform.YProperty, null);
            flakes.RemoveAt(index);
        }
    }

    void AddFlake(int fps)
    {
        var random = Random.Shared;
        double depth = random.NextDouble();
        double radius = 1.15 + 1.6 * depth;
        var drift = new TranslateTransform();
        var flake = new DrawingVisual
        {
            Offset = new Vector(ActualWidth * random.NextDouble(), 0),
            Transform = drift, Opacity = 0.38 + 0.50 * depth
        };
        using (var dc = flake.RenderOpen())
        {
            dc.DrawEllipse(Brushes.LightSteelBlue, null, new Point(0, .38), radius, radius);
            dc.DrawEllipse(Brushes.White, null, new Point(), radius, radius);
        }
        flakes.Add(flake);
        var amplitude = 9 + random.NextDouble() * 22;
        var sway = new DoubleAnimation(-amplitude, amplitude, TimeSpan.FromSeconds(3 + 3 * random.NextDouble()))
        {
            AutoReverse = true, EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut }
        };
        var distance = ActualHeight + 10;
        var fall = new DoubleAnimation(-5, distance - 5, TimeSpan.FromSeconds(distance / (30 + depth * 44)));
        Animate(TranslateTransform.XProperty, sway);
        Animate(TranslateTransform.YProperty, fall);

        void Animate(DependencyProperty property, DoubleAnimation timeline)
        {
            timeline.BeginTime = -timeline.Duration.TimeSpan * random.NextDouble();
            timeline.RepeatBehavior = RepeatBehavior.Forever;
            Timeline.SetDesiredFrameRate(timeline, fps);
            drift.BeginAnimation(property, timeline);
        }
    }
}
