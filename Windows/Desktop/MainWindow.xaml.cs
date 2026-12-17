using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using SendSnow.Core;

namespace SendSnow.Desktop;

public partial class MainWindow : Window
{
    private readonly DesktopModel _model;
    private readonly Dictionary<string, BitmapImage> _paintings = new();
    private Friend[] _recipients = [];
    private bool _refreshing;
    private bool _reading;
    private bool _addingFriend;
    private bool _requestedCode;
    private Gift? _latest;
    private string _page = "";
    private SettingsWindow? _settings;

    public event Action<FrameworkElement>? QuickMenuRequested;

    public MainWindow(DesktopModel model)
    {
        _model = model;
        InitializeComponent();
        DataContext = model;
        Width = Math.Min(Width, SystemParameters.WorkArea.Width);
        Height = Math.Min(Height, SystemParameters.WorkArea.Height);
        StateChanged += (_, _) =>
        {
            bool maximized = WindowState == WindowState.Maximized;
            Frame.Margin = maximized ? new Thickness(7) : new Thickness(0);
            Maximize.Content = maximized ? "\uE923" : "\uE922";
            Maximize.ToolTip = maximized ? "Restore" : "Maximize";
            AutomationProperties.SetName(Maximize, (string)Maximize.ToolTip);
        };
        SizeChanged += (_, _) =>
        {
            // At 150% scaling on a small laptop, let the form take the whole right pane.
            ArtWidth.Width = ActualWidth < 778 ? new GridLength(0) : new GridLength(1, GridUnitType.Star);
        };
        Activated += (_, _) => MarkVisibleMail();
        IsVisibleChanged += (_, _) =>
        {
            if (!IsVisible) _settings?.Close();
        };
        model.Changed += Refresh;
        Closed += (_, _) => model.Changed -= Refresh;
        Refresh();
        if (model.Friends.Count == 0 || model.Requests.Count != 0) ShowFriends();
        else ShowComposer();
    }

    public void ShowFriends() => FriendsNav.IsChecked = true;
    public void ShowComposer() => MailNav.IsChecked = true;

    public void ShowInbox()
    {
        InboxNav.IsChecked = true;
        Scroll.ScrollToTop();
        MarkVisibleMail();
    }

    public void ShowSettings()
    {
        if (_settings == null)
        {
            _settings = new SettingsWindow(_model) { Owner = this };
            _settings.Closed += (_, _) => _settings = null;
            _settings.Show();
        }
        if (_settings.WindowState == WindowState.Minimized)
            _settings.WindowState = WindowState.Normal;
        _settings.Activate();
    }

    private void MarkVisibleMail()
    {
        if (_page != "Inbox" || !IsActive || !IsVisible || WindowState == WindowState.Minimized ||
            _model.Unread == 0 || _reading) return;
        _reading = true;
        try { _model.MarkRead(); }
        finally { _reading = false; }
    }

    private static Visibility When(bool value) => value ? Visibility.Visible : Visibility.Collapsed;

    private void Navigate(object sender, RoutedEventArgs e)
    {
        if (_page == "Friends" && _addingFriend)
        {
            _addingFriend = _requestedCode = false;
            _model.ClosePairing();
        }
        _page = (string)((RadioButton)sender).Tag;
        Mail.Visibility = ThrowArt.Visibility = When(_page == "Mail");
        Friends.Visibility = When(_page == "Friends");
        Inbox.Visibility = When(_page == "Inbox");
        Snowfall.Visibility = When(_page == "Snowfall");
        MapleRoom.Visibility = MaplePortrait.Visibility = When(_page == "Maple");
        Scroll.ScrollToTop();
        Backdrop.ShowPage(_page);
        string? art = _page switch
        {
            "Friends" => "Pair",
            "Inbox" => "Letters",
            "Snowfall" => "Globe",
            _ => null
        };
        Painting.Visibility = When(art != null);
        if (art != null)
        {
            if (!_paintings.TryGetValue(art, out var bitmap))
            {
                bitmap = new BitmapImage(new Uri($"pack://application:,,,/Assets/Studio/{art}.png"));
                bitmap.Freeze();
                _paintings.Add(art, bitmap);
            }
            Painting.Source = bitmap;
        }
        MarkVisibleMail();
        if (IsLoaded && SystemParameters.ClientAreaAnimation)
            Artwork.BeginAnimation(OpacityProperty, new DoubleAnimation(.25, 1, TimeSpan.FromMilliseconds(240))
            {
                FillBehavior = FillBehavior.Stop
            });
        Refresh();
    }

    private void CareForMaple(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: string action } && Enum.TryParse<MapleCare>(action, out var care))
            _model.CareForMaple(care);
    }

    // Updating the recipient list can raise SelectionChanged. Never let a transient
    // deselection on refresh overwrite the intended recipient in the model.
    private void Refresh()
    {
        if (_refreshing) return;
        _refreshing = true;
        try
        {
            bool firstFriend = _recipients.Length == 0 && _model.Friends.Count > 0;
            if (!_recipients.SequenceEqual(_model.Friends))
            {
                _recipients = _model.Friends.ToArray();
                RecipientBox.ItemsSource = _recipients;
            }
            if (!Equals(RecipientBox.SelectedValue, _model.SelectedId))
                RecipientBox.SelectedValue = _model.SelectedId;
            if (_model.Inbox.FirstOrDefault() is { } latest && latest != _latest)
            {
                _latest = latest;
                if (_page == "Inbox") Scroll.ScrollToTop();
            }
            ChooseRecipient.Visibility = When(_recipients.Length > 0);
            AddFirst.Visibility = When(_recipients.Length == 0);
            FriendBadge.Visibility = When(_model.Requests.Count > 0);
            MailBadge.Visibility = When(_model.Unread > 0);
            Signal.Fill = !_model.Connected && !_model.Connecting ? Brushes.LightGray :
                (Brush)FindResource(_model.Connected ? "Mint" : "Apricot");
            AddFriendButton.Visibility = When(!_addingFriend);
            PairingCard.Visibility = When(_addingFriend);
            if (!_model.Connected && !_model.OpeningCode) _requestedCode = false;
            if (_addingFriend && _model.Connected && !_requestedCode)
            {
                _requestedCode = true;
                _model.OpenPairing();
            }
            NewCodeButton.IsEnabled = _model.Connected && !_model.OpeningCode;
            CodeHint.Text = _model.HasFriendCode ? "Share privately. Expires in 5 minutes."
                : _model.OpeningCode ? "Creating your code…"
                : _model.Connected ? "Create a code to invite a friend." : "You need to be online to create or enter a code.";
            InviteButton.Content = _model.FindingFriend ? "Looking for friend…" : "Send invite";
            int used = new StringInfo(_model.Note).LengthInTextElements;
            Remaining.Text = $"{used}/120";
            string reason = used > 120 || Encoding.UTF8.GetByteCount(_model.Note) > 800
                ? "Shorten your note a little to send it."
                : _recipients.Length == 0 ? "Add a friend first, or preview a snowball here."
                : !_model.Connected ? "Go online to send your snowball."
                : !_recipients.Any(f => f.Id == _model.SelectedId && f.Online)
                    ? "Your friend can collect this snowball when they come back online." : "";
            WaitReason.Text = reason;
            WaitReason.Visibility = When(reason.Length != 0);
            SendGlyph.Text = _model.Delivered ? "\uE73E" : _model.Queued || _model.Sending ? "\uE823" : "\uE724";
            InboxHint.Text = _model.Inbox.Count == 0 ? "Your friend’s notes will land here."
                : "Snowballs sent while you were away are marked as missed.";
            ComposeButton.Content = _recipients.Length == 0 ? "Add a friend" : "Send a snowball";
            if (firstFriend && IsLoaded && _page == "Friends" && _model.Requests.Count == 0) ShowComposer();
        }
        finally { _refreshing = false; }
        MarkVisibleMail();
    }

    private void ChooseFriend(object sender, SelectionChangedEventArgs e)
    {
        if (!_refreshing && RecipientBox.SelectedItem is Friend friend)
            _model.SelectedId = friend.Id;
    }

    private void OnShortcut(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.OemComma && Keyboard.Modifiers == ModifierKeys.Control)
        {
            e.Handled = true;
            if (!e.IsRepeat) ShowSettings();
        }
        else if (e.Key == Key.M && Keyboard.Modifiers == (ModifierKeys.Control | ModifierKeys.Shift))
        {
            e.Handled = true;
            if (!e.IsRepeat) QuickMenuRequested?.Invoke(QuickMenuButton);
        }
        else if (_page == "Mail" && e.Key == Key.Enter && Keyboard.Modifiers == ModifierKeys.Control)
        {
            e.Handled = true;
            if (!e.IsRepeat && Send.IsEnabled) SendSnow(sender, e);
        }
    }

    private void InviteOnEnter(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        if (!e.IsRepeat && InviteButton.IsEnabled) _model.Invite();
    }

    private void OpenFriends(object sender, RoutedEventArgs e) => ShowFriends();
    private void OpenSettings(object sender, RoutedEventArgs e) => ShowSettings();
    private void OpenQuickMenu(object sender, RoutedEventArgs e) => QuickMenuRequested?.Invoke(QuickMenuButton);
    private void ToggleSnowfall(object sender, RoutedEventArgs e) => _model.ToggleSnowfall();
    private void PreviewSnowfall(object sender, RoutedEventArgs e) => _model.PreviewSnowfall();
    private void FinishNameEdit(object sender, KeyboardFocusChangedEventArgs e) => _model.FinishNameEdit();
    private void ToggleConnection(object sender, RoutedEventArgs e) => _model.ToggleConnection();
    private void CopyCode(object sender, RoutedEventArgs e) => _model.CopyCode();
    private void NewCode(object sender, RoutedEventArgs e) => _model.OpenPairing();
    private void Invite(object sender, RoutedEventArgs e) => _model.Invite();

    private void ToggleAdding(object sender, RoutedEventArgs e)
    {
        _addingFriend = !_addingFriend;
        if (!_addingFriend)
        {
            _requestedCode = false;
            _model.ClosePairing();
        }
        Refresh();
    }

    private void Accept(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: Friend friend }) _model.Accept(friend.Id);
    }

    private void Decline(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: Friend friend }) _model.Decline(friend.Id);
    }

    private void Remove(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: Friend friend } &&
            MessageBox.Show(this, $"Remove {friend.Name} from your friends?", "SendSnow",
                MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes)
            _model.Remove(friend.Id);
    }

    private void Compose(object sender, RoutedEventArgs e)
    {
        if (_model.Friends.Count == 0) ShowFriends();
        else ShowComposer();
    }

    private void WriteTo(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: Friend friend }) WriteTo(friend.Id);
    }

    private void Reply(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: Gift gift }) WriteTo(gift.SenderId);
    }

    private void WriteTo(string id)
    {
        if (!_model.Friends.Any(f => f.Id == id))
        {
            ShowFriends();
            return;
        }
        _model.SelectedId = id;
        ShowComposer();
        Draft.Focus();
    }

    private void SendSnow(object sender, RoutedEventArgs e)
    {
        if (!Send.IsEnabled) return;
        bool showArtwork = Artwork.IsVisible && Artwork.ActualWidth > 0;
        if (_model.Send(!showArtwork) && showArtwork) Toss();
    }

    private void PreviewSnow(object sender, RoutedEventArgs e)
    {
        _model.Preview();
    }

    private void Toss()
    {
        if (!SystemParameters.ClientAreaAnimation || Artwork.ActualWidth == 0) return;
        // The illustration resets by itself. New throws replace these clocks.
        static DoubleAnimation Arc(double end, int ms) => new(0, end, TimeSpan.FromMilliseconds(ms))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn },
            FillBehavior = FillBehavior.Stop
        };
        var fade = new DoubleAnimationUsingKeyFrames { FillBehavior = FillBehavior.Stop };
        fade.KeyFrames.Add(new LinearDoubleKeyFrame(1, TimeSpan.FromMilliseconds(120)));
        fade.KeyFrames.Add(new LinearDoubleKeyFrame(0, TimeSpan.FromMilliseconds(290)));
        fade.KeyFrames.Add(new LinearDoubleKeyFrame(0, TimeSpan.FromMilliseconds(490)));
        fade.KeyFrames.Add(new LinearDoubleKeyFrame(1, TimeSpan.FromMilliseconds(750)));
        Ball.BeginAnimation(OpacityProperty, fade);
        Trail.BeginAnimation(TranslateTransform.XProperty, Arc(136, 310));
        Trail.BeginAnimation(TranslateTransform.YProperty, Arc(-290, 310));
        Spin.BeginAnimation(RotateTransform.AngleProperty, Arc(36, 310));
        var wrist = Arc(-10, 210);
        wrist.AutoReverse = true;
        Hand.BeginAnimation(RotateTransform.AngleProperty, wrist);
    }

    private void MinimizeWindow(object sender, RoutedEventArgs e) => SystemCommands.MinimizeWindow(this);
    private void ToggleMaximize(object sender, RoutedEventArgs e)
    {
        if (WindowState == WindowState.Maximized) SystemCommands.RestoreWindow(this);
        else SystemCommands.MaximizeWindow(this);
    }
    private void CloseWindow(object sender, RoutedEventArgs e) => Close();
}
