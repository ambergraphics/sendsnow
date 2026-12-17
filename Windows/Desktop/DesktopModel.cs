using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Windows;
using System.Windows.Threading;
using SendSnow.Core;

namespace SendSnow.Desktop;

internal enum MapleCare { None, Feed, Pet, Play }

public sealed class DesktopModel : INotifyPropertyChanged, IDisposable
{
    private readonly Dispatcher ui = Dispatcher.CurrentDispatcher;
    private readonly SnowClient client;
    private SnowState state;
    private readonly SnowOverlay overlay;
    private readonly DispatcherTimer saveTimer = new() { Interval = TimeSpan.FromMilliseconds(400) };
    private readonly DispatcherTimer success = new() { Interval = TimeSpan.FromSeconds(2) };
    private string name, note = "", inviteCode = "";
    private string? selected, feedback;
    private (string Recipient, string Note)? sent;
    private bool snowfall, snowOverApps, useLowPowerSnow, autoConnect, disposed, dirty;
    private int intensity;
    private DateTimeOffset lastRead;
    private bool mapleVisible;
    private MapleCare lastMapleCare;

    public event PropertyChangedEventHandler? PropertyChanged;
    public event Action? Changed;
    internal event Action? Invitation;
    internal event Action<MapleCare>? MapleCaredFor;

    internal DesktopModel(Settings saved, SnowOverlay overlay)
    {
        this.overlay = overlay;
        client = new SnowClient(saved.Profile);
        state = client.State;
        selected = Friends.FirstOrDefault(f => f.Id == saved.SelectedId)?.Id ?? Friends.FirstOrDefault()?.Id;
        name = saved.Profile.Name;
        autoConnect = saved.AutoConnect;
        lastRead = saved.LastRead;
        snowfall = saved.Snowfall;
        snowOverApps = saved.SnowOverApps;
        useLowPowerSnow = saved.UseLowPowerSnow;
        intensity = Math.Clamp(saved.Intensity, 0, 100);
        mapleVisible = saved.MapleVisible;
        MapleX = Math.Clamp(saved.MapleX, 0, 1);
        MapleY = Math.Clamp(saved.MapleY, 0, 1);
        lastMapleCare = saved.LastMapleCare;
        overlay.WeatherChanged += RefreshSnowfallStatus;
        saveTimer.Tick += (_, _) => Save();
        success.Tick += (_, _) =>
        {
            success.Stop();
            Delivered = Queued = false;
            Notify(nameof(Delivered), nameof(Queued), nameof(CanSend), nameof(SendLabel));
        };
        client.Changed += OnState;
        client.Requested += _ => ui.InvokeAsync(() => { if (!disposed) Invitation?.Invoke(); });
        client.Arrived += gift => ui.InvokeAsync(() =>
        {
            if (!disposed && autoConnect && !gift.Missed) overlay.Receive(gift.Name, gift.Note, gift.Maple);
        });
    }

    internal void Start()
    {
        ConfigureWeather();
        if (autoConnect) client.Connect();
    }

    public string Name
    {
        get => name;
        set
        {
            if (name == value) return;
            name = value;
            client.Rename(value);
            ScheduleSave();
            Notify(nameof(Name));
        }
    }

    public string Note
    {
        get => note;
        set
        {
            if (note == value) return;
            note = value;
            Notify(nameof(Note), nameof(CanSend));
        }
    }

    internal void FinishNameEdit()
    {
        if (name != client.Name)
        {
            name = client.Name;
            Notify(nameof(Name));
        }
        client.RefreshPresence();
    }

    public string InviteCode
    {
        get => inviteCode;
        set
        {
            if (inviteCode == value) return;
            inviteCode = value;
            Notify(nameof(InviteCode), nameof(CanInvite));
        }
    }

    public string? SelectedId
    {
        get => selected;
        set
        {
            if (selected == value || !Friends.Any(f => f.Id == value)) return;
            selected = value;
            Delivered = Queued = false;
            ScheduleSave();
            Notify(nameof(SelectedId), nameof(CanSend), nameof(Delivered), nameof(Queued), nameof(SendLabel));
        }
    }

    public bool Snowfall
    {
        get => snowfall;
        set
        {
            if (snowfall == value) return;
            snowfall = value;
            WeatherChanged(nameof(Snowfall), nameof(SnowfallAction));
        }
    }

    public bool SnowOverApps
    {
        get => snowOverApps;
        set
        {
            if (snowOverApps == value) return;
            snowOverApps = value;
            WeatherChanged(nameof(SnowOverApps));
        }
    }

    public bool UseLowPowerSnow
    {
        get => useLowPowerSnow;
        set
        {
            if (useLowPowerSnow == value) return;
            useLowPowerSnow = value;
            WeatherChanged(nameof(UseLowPowerSnow));
        }
    }

    public int Intensity
    {
        get => intensity;
        set
        {
            int bounded = Math.Clamp(value, 0, 100);
            if (intensity == bounded) return;
            intensity = bounded;
            WeatherChanged(nameof(Intensity));
        }
    }

    public string SnowfallStatus => overlay.WeatherStatus;
    public string SnowfallAction => Snowfall ? "Pause snowfall" : "Resume snowfall";
    public void ToggleSnowfall() => Snowfall = !Snowfall;
    public void PreviewSnowfall() => overlay.PreviewSnowfall();

    public bool MapleVisible
    {
        get => mapleVisible;
        set
        {
            if (mapleVisible == value) return;
            mapleVisible = value;
            ScheduleSave();
            NotifyProperties(nameof(MapleVisible));
        }
    }

    public string MapleStatus => lastMapleCare switch
    {
        MapleCare.Feed => "Maple had a snack.",
        MapleCare.Pet => "Maple purred when you pet her.",
        MapleCare.Play => "Maple played with her yarn.",
        _ => "Is it time for a snack?"
    };

    internal double MapleX { get; private set; }
    internal double MapleY { get; private set; }

    internal void MoveMaple(double x, double y)
    {
        MapleX = Math.Clamp(x, 0, 1);
        MapleY = Math.Clamp(y, 0, 1);
        ScheduleSave();
    }

    internal void CareForMaple(MapleCare care)
    {
        lastMapleCare = care;
        ScheduleSave();
        NotifyProperties(nameof(MapleStatus));
        MapleCaredFor?.Invoke(care);
    }

    private void RefreshSnowfallStatus() => NotifyProperties(nameof(SnowfallStatus));

    private void ConfigureWeather() => overlay.Configure(Snowfall, SnowOverApps, Intensity, UseLowPowerSnow);

    private void WeatherChanged(params string[] properties)
    {
        ConfigureWeather();
        ScheduleSave();
        NotifyProperties(properties);
    }

    public string MyCode => state.ShortCode ?? "— — — — — —";
    public bool HasFriendCode => state.ShortCode != null;
    public bool OpeningCode => state.OpeningCode;
    public bool FindingFriend => state.FindingFriend;
    public bool CanInvite => Connected && !FindingFriend &&
        (SnowClient.IsShortCode(InviteCode.Trim()) || InviteCode.Trim().Length == 65);
    public string Status => feedback ?? state.Status;
    public string ConnectionLabel => Connected ? "Online" : autoConnect ? "Connecting…" : "Offline";
    public string ConnectionAction => autoConnect ? "Go offline" : "Go online";
    public string ConnectionHint => autoConnect ? "Go offline to pause incoming snowballs." : "Go online to collect Missed Mail.";
    public string SendLabel => Sending ? "Sending…" : Delivered ? "Delivered" : Queued ? "Queued" : "Send snowball";
    public bool Connected => state.Connected;
    public bool Connecting => state.Connecting;
    public bool Sending => state.Sending;
    public bool Delivered { get; private set; }
    public bool Queued { get; private set; }
    public bool CanSend => Connected && !Sending && !Delivered && !Queued &&
        Friends.Any(f => f.Id == selected) &&
        Encoding.UTF8.GetByteCount(Note) <= 800 && new StringInfo(Note).LengthInTextElements <= 120;
    public int Unread => Inbox.Count(gift => gift.ReceivedAt > lastRead);
    public IReadOnlyList<Friend> Friends => state.Friends;
    public IReadOnlyList<Friend> Requests => state.Requests;
    public IReadOnlyList<Gift> Inbox => state.Inbox;

    public void ToggleConnection()
    {
        autoConnect = !autoConnect;
        if (autoConnect) client.Connect();
        else
        {
            overlay.DismissArrival();
            client.Disconnect();
        }
        ScheduleSave();
        Notify(nameof(ConnectionLabel), nameof(ConnectionAction), nameof(ConnectionHint));
    }

    public void CopyCode()
    {
        if (state.ShortCode is not { } code) return;
        try
        {
            Clipboard.SetText(code);
            feedback = "Code copied. Share it privately with your friend.";
        }
        catch (ExternalException) { feedback = "Clipboard busy. Try copying again."; }
        Notify(nameof(Status));
    }

    public void Invite()
    {
        if (CanInvite && client.Invite(InviteCode) && !client.State.FindingFriend) InviteCode = "";
    }

    public void OpenPairing() => client.OpenPairing();
    public void ClosePairing() => client.ClosePairing();

    public void Accept(string id) => client.Respond(id, true);
    public void Decline(string id) => client.Respond(id, false);
    public void Remove(string id) => client.Remove(id);

    public bool Send(bool useOverlay)
    {
        if (!CanSend || selected == null) return false;
        sent = (selected, note);
        client.Send(selected, note);
        if (Sending && useOverlay) overlay.Throw();
        return Sending;
    }

    public void Preview()
    {
        if (Encoding.UTF8.GetByteCount(Note) > 800 || new StringInfo(Note).LengthInTextElements > 120)
        {
            feedback = "Shorten your note a little to preview it.";
            Notify(nameof(Status));
            return;
        }
        overlay.Receive("Preview", Note, true);
        feedback = "Preview only. Nothing was sent.";
        Notify(nameof(Status));
    }

    public void MarkRead()
    {
        if (Unread == 0) return;
        lastRead = Inbox.Max(gift => gift.ReceivedAt);
        ScheduleSave();
        Notify(nameof(Unread));
    }

    private void OnState()
    {
        // Never block a socket callback on the window thread.
        if (ui.CheckAccess()) Refresh();
        else ui.InvokeAsync(Refresh);
    }

    private void Refresh()
    {
        if (disposed) return;
        var previous = state;
        state = client.State;
        feedback = null;
        if (!previous.Inbox.SequenceEqual(Inbox)) ScheduleSave();
        if (!previous.Friends.SequenceEqual(Friends))
        {
            if (!Friends.Any(f => f.Id == selected))
            {
                selected = Friends.FirstOrDefault()?.Id;
                // A draft should never be silently addressed to a different person.
                if (previous.Friends.Count != 0) note = "";
            }
            ScheduleSave();
        }
        if (!Connected) Delivered = Queued = false;
        if (sent is { } draft && !Sending)
        {
            if ((state.Delivered || state.Queued) && selected == draft.Recipient)
            {
                if (note == draft.Note) note = "";
                Delivered = state.Delivered;
                Queued = state.Queued;
                success.Stop();
                success.Start();
            }
            sent = null;
        }
        Notify(nameof(Status), nameof(Connected), nameof(Connecting), nameof(ConnectionLabel),
               nameof(ConnectionAction), nameof(ConnectionHint),
               nameof(Inbox), nameof(Unread), nameof(Friends), nameof(Requests), nameof(SelectedId),
               nameof(Note), nameof(Delivered), nameof(Queued), nameof(Sending), nameof(SendLabel), nameof(CanSend),
               nameof(MyCode), nameof(HasFriendCode), nameof(OpeningCode), nameof(FindingFriend), nameof(CanInvite));
    }

    private void Notify(params string[] properties)
    {
        NotifyProperties(properties);
        Changed?.Invoke();
    }

    private void NotifyProperties(params string[] properties)
    {
        foreach (var prop in properties) PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(prop));
    }

    private void ScheduleSave()
    {
        dirty = true;
        saveTimer.Stop();
        saveTimer.Start();
    }

    private void Save()
    {
        saveTimer.Stop();
        if (!dirty) return;
        try
        {
            new Settings(client.Export(), autoConnect, Snowfall, Intensity, selected, lastRead,
                SnowOverApps, UseLowPowerSnow, MapleVisible, MapleX, MapleY, lastMapleCare).Save();
            dirty = false;
        }
        catch (Exception e) when (e is IOException or CryptographicException or UnauthorizedAccessException)
        {
            feedback = "Couldn’t save changes on this PC. Check the available disk space.";
            if (!disposed) Notify(nameof(Status));
        }
    }

    public void Dispose()
    {
        disposed = true;
        overlay.WeatherChanged -= RefreshSnowfallStatus;
        success.Stop();
        Save();
        client.Dispose();
    }
}
