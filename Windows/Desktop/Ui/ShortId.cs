using System;
using System.Globalization;
using System.Windows.Data;

namespace SendSnow.Desktop.Ui;

// Use the same five-character hint as Friends on macOS, so identical
// display names can be distinguished without exposing a full invite code.
public sealed class ShortId : IValueConverter
{
    public object Convert(object value, Type type, object parameter, CultureInfo culture) =>
        value is string { Length: >= 5 } id ? id[..5] : "";

    public object ConvertBack(object value, Type type, object parameter, CultureInfo culture) =>
        Binding.DoNothing;
}
