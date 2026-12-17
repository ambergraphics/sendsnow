using System.Diagnostics;
using System.Text.Json;
using SendSnow.Core;

// Run the real Windows networking assembly on the Mac and use the actual Swift
// client as the other peer. Neither touches the installed app's profile.
using var windows = new SnowClient(new SnowProfile { Name = "Winter" });
int arrivals = 0;
windows.Arrived += gift =>
{
    if (!gift.Missed) Interlocked.Increment(ref arrivals);
};
using var mac = new Process
{
    StartInfo = new ProcessStartInfo(args.Single())
    {
        UseShellExecute = false,
        RedirectStandardInput = true,
        StandardInputEncoding = new System.Text.UTF8Encoding(false),
        RedirectStandardOutput = true
    }
};

async Task WaitFor(string label, Func<bool> ready, int seconds = 20)
{
    var timer = Stopwatch.StartNew();
    while (!ready())
    {
        if (mac.HasExited || timer.Elapsed.TotalSeconds > seconds)
            throw new InvalidOperationException(label);
        await Task.Delay(50);
    }
    Console.WriteLine($"PASS .NET: {label}");
}

async Task<string> Signal(string label, int seconds)
{
    try
    {
        return await mac.StandardOutput.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(seconds))
            ?? throw new InvalidOperationException(label);
    }
    catch (TimeoutException) { throw new InvalidOperationException(label); }
}

async Task ExpectSignal(string signal, int seconds)
{
    if (await Signal(signal, seconds) != signal) throw new InvalidOperationException(signal);
}

mac.Start();
try
{
    windows.Connect();
    await WaitFor("WSS connection", () => windows.State.Connected, 40);
    windows.OpenPairing();
    await WaitFor("six-digit code is subscribed", () => windows.State.ShortCode != null);
    var windowsCode = windows.State.ShortCode ?? throw new InvalidOperationException("Windows short code");
    if (windowsCode.Length != 6 || !windowsCode.All(char.IsAsciiDigit))
        throw new InvalidOperationException("Windows short code format");
    await mac.StandardInput.WriteLineAsync(windowsCode + " " + windows.Id);
    var identity = (await Signal("Swift code", 45)).Split(' ');
    if (identity.Length != 2 || identity[0].Length != 6
        || !identity[0].All(char.IsAsciiDigit) || identity[1].Length != 43)
        throw new InvalidOperationException("Swift short code format");
    var code = identity[0];
    var id = identity[1];
    await WaitFor("Mac invited Windows by code", () =>
        windows.State.Requests.Any(f => f.Id == id && f.Name == "Mac North"));
    windows.Respond(id, false);
    if (await Signal("decline reached Mac", 25) != "declined" || windows.State.Friends.Count != 0)
        throw new InvalidOperationException("declining a request");
    windows.ClosePairing();
    if (!windows.Invite(code)) throw new InvalidOperationException("Windows starts short-code lookup");
    bool Online() => windows.State.Friends.Any(f => f.Id == id && f.Online);
    await WaitFor("Mac accepted Windows invitation", Online);

    windows.Send(id, "Лови снежок! ❄️");
    await WaitFor("Mac acknowledged note", () => windows.State is { Delivered: true, Sending: false }, 12);
    await WaitFor("Mac note and Maple in inbox", () =>
        windows.State.Inbox.Any(g => g.SenderId == id && g.Name == "Mac North"
            && g.Note == "И тебе, zima! ❤️" && g.Maple));

    await ExpectSignal("acknowledged", 60);
    var inbox = windows.State.Inbox;
    if (inbox.Count != 2 || !inbox.Any(g => g.SenderId == id && g.Note == "" && !g.Maple))
        throw new InvalidOperationException("plain snowball after reconnect");
    await WaitFor("plain snowball, no duplicate", () => Volatile.Read(ref arrivals) == 2);

    windows.Disconnect();
    await WaitFor("offline presence", () => !windows.State.Connected && !Online());
    await mac.StandardInput.WriteLineAsync("windows-offline");
    await ExpectSignal("mac-offline", 20);
    if (windows.State.Inbox.Count != 2 || Volatile.Read(ref arrivals) != 2)
        throw new InvalidOperationException("arrival while Windows was offline");
    windows.Rename("Winter Light");
    windows.Connect();
    const string missedNote = "For Windows, when you’re back ❤️";
    await WaitFor("Windows receives missed Mac note after returning online", () =>
        windows.State.Connected
        && windows.State.Inbox.Any(g => g.SenderId == id && g.Note == missedNote && g.Missed), 40);
    var saved = JsonSerializer.Deserialize<SnowProfile>(JsonSerializer.SerializeToUtf8Bytes(windows.Export()))
        ?? throw new InvalidOperationException("Windows profile decode");
    using (var restored = new SnowClient(saved))
    {
        if (restored.Id != windows.Id || restored.Name != "Winter Light"
            || restored.State.Inbox.Count(g => g.Note == missedNote && g.Missed) != 1
            || Volatile.Read(ref arrivals) != 2)
            throw new InvalidOperationException("Windows profile reload and missed inbox without another overlay");
    }

    windows.Send(id, "For Mac, when you’re back ❄️");
    await WaitFor("Mac-offline note accepted by relay", () =>
        windows.State is { Queued: true, Sending: false, Delivered: false }, 15);
    windows.Disconnect();
    await mac.StandardInput.WriteLineAsync("windows-offline-with-reply");
    mac.StandardInput.Close();
    await ExpectSignal("mac-inbox-restored", 45);

    windows.Connect();
    await WaitFor("Windows reconnects with saved friend and updated display name", () =>
        windows.State.Connected && windows.State.Friends.Any(f => f.Id == id && f.Online && f.Name == "Mac North Star"), 40);
    if (windows.State.Inbox.Count != 3 || Volatile.Read(ref arrivals) != 2)
        throw new InvalidOperationException("duplicate Windows inbox entry after reconnect");
    windows.Remove(id);
    await mac.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(15));
    if (mac.ExitCode != 0 || windows.State.Friends.Count != 0)
        throw new InvalidOperationException("removal on both peers");
    Console.WriteLine("PASS Swift ↔ .NET over WSS");
    return 0;
}
catch (Exception error)
{
    // Do not dump code, identity, relay data or personal profile contents on failure.
    var step = error is InvalidOperationException ? error.Message : error.GetType().Name;
    Console.Error.WriteLine($"FAIL .NET: {step} (connected={windows.State.Connected}). Check WSS and retry.");
    return 1;
}
finally
{
    if (!mac.HasExited) mac.Kill();
}
