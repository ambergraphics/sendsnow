using System.Windows;

namespace SendSnow.Desktop.Ui;

public static class ButtonAppearance
{
    public static readonly DependencyProperty AllowsMotionProperty = DependencyProperty.RegisterAttached(
        "AllowsMotion", typeof(bool), typeof(ButtonAppearance), new PropertyMetadata(true));

    public static void SetAllowsMotion(DependencyObject target, bool value) => target.SetValue(AllowsMotionProperty, value);
    public static bool GetAllowsMotion(DependencyObject target) => (bool)target.GetValue(AllowsMotionProperty);

    public static readonly DependencyProperty HighContrastProperty = DependencyProperty.RegisterAttached(
        "HighContrast", typeof(bool), typeof(ButtonAppearance), new PropertyMetadata(false));

    public static void SetHighContrast(DependencyObject target, bool value) => target.SetValue(HighContrastProperty, value);
    public static bool GetHighContrast(DependencyObject target) => (bool)target.GetValue(HighContrastProperty);
}
