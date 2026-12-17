// dotnet run --project Tests/WindowsCore
using System.Runtime.CompilerServices;
using SendSnow.Core;

static void Check(bool ok, [CallerArgumentExpression(nameof(ok))] string? expression = null)
{
    if (!ok) throw new Exception($"Check failed: {expression}");
}

static void Invitations()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    a.Invite(b.Code);
    Check(a.State.Status.Contains("online") && !a.State.Connecting);
    a.Connect();
    a.Connect();
    Check(a.State is { Connected: false, Connecting: true });
    lab[a].Link(true);
    lab.Connect(b);
    Check(a.Code.Length == 65 && a.Id.Length == 43);
    foreach (var invalid in new[] { "", a.Code, b.Code[..64], b.Code + "!", "!" + b.Code[1..],
                                   new string('A', 43) + b.Code[43..], b.Code[..64] + "!" })
    {
        a.Invite(invalid);
        Check(lab.Count == 0 && a.State.Status.Contains("valid code"));
    }

    // Correct public key, wrong token. It must not reach the requests UI.
    a.Invite(b.Id + (b.Code[43] == 'A' ? "B" : "A") + b.Code[44..]);
    Check(lab.Count == 1);
    lab.Pump();
    Check(b.State.Requests.Count == 0);

    int prompts = 0;
    b.Requested += _ => prompts++;
    a.Invite("  " + b.Code + "\n");
    a.Invite(b.Code);
    Check(lab.Count == 2 && b.State.Requests.Count == 0);
    lab.Pump();
    Check(prompts == 1 && b.State.Requests.Single().Id == a.Id);
    b.Respond(a.Id, false);
    lab.Pump();
    Check(a.State.Status.Contains("declined") && a.State.Friends.Count == 0 && b.State.Friends.Count == 0);
    lab.Pair(a, b);
    a.Invite(b.Code);
    Check(lab.Count == 0 && prompts == 2 && a.State.Friends.Count == 1 && b.State.Requests.Count == 0);
}

static void Consent()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    var identity = new Wire(a.Export());
    lab.Connect(a);
    lab.Connect(b);
    lab.Enqueue(identity, b, "accept");
    lab.Enqueue(identity, b, "snow");
    lab.Pump();
    Check(b.State.Friends.Count == 0 && b.State.Inbox.Count == 0);

    a.Invite(b.Code);
    lab.Pump();
    b.Send(a.Id, "before accepting");
    Check(!b.State.Sending && lab.Count == 0);
    lab.Enqueue(identity, b, "snow");
    lab.Pump();
    Check(b.State.Requests.Count == 1 && b.State.Inbox.Count == 0);
    lab.Advance(601);
    b.Respond(a.Id, true);
    lab.Pump();
    Check(a.State.Friends.Count == 0); // too late, explicit retry required
    a.Invite(b.Code);
    lab.Pump();
    Check(a.State.Friends.Single().Id == b.Id && b.State.Friends.Count == 1);
}

static void IntegrityAndReceipts()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    using var c = lab.Client("West");
    lab.Pair(a, b);
    lab.Pair(a, c);
    var sender = new Wire(a.Export());
    var recipient = new Wire(b.Export());
    var arrivals = new List<Gift>();
    b.Arrived += arrivals.Add;
    a.Send(b.Id, "  Привет!\n❤️  ");
    a.Send(b.Id, "double click");
    Check(a.State is { Sending: true, Delivered: false } && lab.Count == 1);
    var frame = lab.Take();
    var ticket = recipient.Open(frame, lab.GetUtcNow())!.Value.Message.Id;

    // Change the sender, nonce, ciphertext and tag independently.
    foreach (int i in new[] { 0, 32, 44, frame.Length - 1 })
    {
        var changed = frame.ToArray();
        changed[i] ^= 1;
        lab.Enqueue(b, changed);
    }
    lab.Enqueue(b, frame[..60]);
    lab.Enqueue(b, new byte[4096]);
    lab.Enqueue(b, new byte[61]);
    lab.Enqueue(c, frame);
    lab.Enqueue(a, frame);
    lab.Enqueue(sender, b, "snow", age: 24 * 60 * 60);
    lab.Enqueue(sender, b, "snow", age: -90);
    lab.Enqueue(sender, b, "snow", id: Guid.Empty);
    lab.Enqueue(recipient, a, "ack", reply: Guid.NewGuid());
    lab.Enqueue(new Wire(c.Export()), a, "ack", reply: ticket);
    lab.Pump();
    Check(arrivals.Count == 0 && a.State.Inbox.Count == 0 && b.State.Inbox.Count == 0 && c.State.Inbox.Count == 0);
    Check(a.State.Sending && !a.State.Delivered);

    lab.Enqueue(b, frame);
    lab.Pump();
    Check(a.State is { Sending: false, Delivered: true } && a.State.Status.Contains("Delivered"));
    Check(arrivals.Single() == b.State.Inbox.Single());
    Check(arrivals[0] is { Note: "Привет! ❤️", Name: "North", Maple: true });
    lab.Enqueue(sender, b, "snow"); // second packet within one second
    lab.Pump();
    lab.Advance(2);
    lab.Enqueue(b, frame); // replay outside the per-second cooldown
    lab.Pump();
    Check(arrivals.Count == 1 && b.State.Inbox.Count == 1);
    b.Send(a.Id, "");
    lab.Pump();
    Check(b.State.Delivered && a.State.Inbox.Single().Note == "");
}

static void TimeoutAndPresence()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    lab.Pair(a, b);
    lab[a].Writable = false;
    a.Send(b.Id, "blocked");
    Check(!a.State.Sending && lab.Count == 0 && a.State.Status.Contains("retry"));
    lab[a].Writable = true;
    a.Send(b.Id, "lost");
    var key = new Wire(b.Export());
    var ticket = key.Open(lab.Take(), lab.GetUtcNow())!.Value.Message.Id;
    lab.Advance(9);
    Check(a.State.Sending);
    lab.Advance(1);
    Check(!a.State.Sending && !a.State.Delivered && a.State.Status.Contains("unconfirmed"));
    a.Send(b.Id, "retry");
    lab.Take();
    lab.Enqueue(key, a, "ack", reply: ticket);
    lab.Pump();
    Check(a.State.Sending && !a.State.Delivered);

    lab[a].Link(false);
    Check(a.State is { Connected: false, Connecting: true, Sending: false, Delivered: false });
    Check(!a.State.Friends.Single().Online && a.State.Queued);
    lab[a].Link(true);
    lab.Pump();
    Check(a.State.Friends.Single().Online);

    var stale = lab[b];
    b.Disconnect();
    lab.Pump();
    Check(a.State.Connected && !a.State.Friends.Single().Online);
    lab.Advance(75);
    lab.Connect(b);
    lab.Pump();
    stale.Link(false); // The old relay cannot move a new connection offline.
    Check(b.State.Connected);
    Check(a.State.Friends.Single().Online && b.State.Friends.Single().Online && b.State.Inbox.Count == 0);
}

static void Limits()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    lab.Pair(a, b);
    var longNote = new string('a', 119) + "👩‍💻";
    a.Rename(new string('m', 19) + "🎿suffix");
    a.Send(b.Id, longNote + "suffix");
    lab.Pump();
    var first = b.State.Inbox.Single();
    Check(first.Note == longNote && first.Name == new string('m', 19) + "🎿");
    a.Send(b.Id, "too fast");
    Check(!a.State.Sending && lab.Count == 0);
    lab.Advance(2);
    a.Send(b.Id, "a" + new string('\u0301', 401)); // one grapheme, over 800 UTF-8 bytes
    Check(!a.State.Sending && lab.Count == 0 && a.State.Status.Contains("shorter"));
    for (int i = 0; i < 13; i++)
    {
        a.Send(b.Id, $"ball {i}");
        lab.Pump();
        Check(a.State.Delivered);
        lab.Advance(1.2);
    }
    Check(b.State.Inbox.Count == 14 && b.State.Inbox[0].Note == "ball 12" && b.State.Inbox[^1].Note == longNote);

    var key = new Wire(b.Export());
    for (int i = 0; i < 21; i++)
        lab.Enqueue(new Wire(new SnowProfile()), b, "invite", token: key.Token);
    lab.Pump();
    Check(b.State.Requests.Count == 20);
}

static void RestartAndRemoval()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    lab.Pair(a, b);
    a.Send(b.Id, "across sessions");
    lab.Pump();
    var profile = b.Export();
    Check(!profile.Friends.Single().Online && b.State.Friends.Single().Online);
    var code = b.Code;
    b.Disconnect();
    profile.Friends.AddRange([profile.Friends[0], new Friend(b.Id, "self", true), new Friend("?", "invalid", true)]);
    using var restored = lab.Restore(profile);
    Check(restored.Code == code && !restored.State.Friends.Single().Online &&
          restored.State.Inbox.Single().Note == "across sessions");
    lab.Connect(restored);
    lab.Pump();
    Check(restored.State.Friends.Single().Online);
    lab.Advance(2);
    a.Send(restored.Id, "in flight");
    var inFlight = lab.Take();
    a.Remove(restored.Id);
    lab.Pump();
    lab.Enqueue(restored, inFlight);
    lab.Pump();
    Check(!a.State.Sending && a.Export().Friends.Count == 0 && restored.Export().Friends.Count == 0);
    Check(restored.State.Inbox.Single().Note == "across sessions");
}

static void MissedMail()
{
    var lab = new Lab();
    using var a = lab.Client("North");
    using var b = lab.Client("South");
    lab.Pair(a, b);
    b.Disconnect();
    lab.Pump();
    a.Rename("Winter Name");
    foreach (string note in new[] { "See you later", "Look outside" })
    {
        lab.Advance(2);
        a.Send(b.Id, note);
        lab.Pump();
        Check(a.State is { Sending: false, Delivered: false, Queued: true });
        Check(b.State.Inbox.Count == 0);
    }
    lab.Advance(120);
    a.Disconnect();
    lab.Pump();
    var arrived = new List<Gift>();
    b.Arrived += arrived.Add;
    lab.Connect(b);
    lab.Pump();
    Check(arrived.Count == 2 && arrived.All(g => g.Missed && g.Name == "Winter Name" && g.Id != Guid.Empty));
    Check(b.State.Inbox[0].Note == "Look outside" && b.State.Inbox[1].Note == "See you later");
    Check(!b.State.Friends.Single().Online);
    var saved = System.Text.Json.JsonSerializer.Deserialize<SnowProfile>(System.Text.Json.JsonSerializer.Serialize(b.Export()))!;
    b.Disconnect();
    using var restarted = lab.Restore(saved);
    Check(restarted.State.Inbox.SequenceEqual(b.State.Inbox));
    lab.Connect(restarted);
    lab.Enqueue(new Wire(a.Export()), restarted, "snow", age: 120, id: arrived[0].Id);
    lab.Pump();
    Check(restarted.State.Inbox.Count == 2);
    lab.Connect(a);
    lab.Pump();
    a.Send(restarted.Id, "Home now");
    lab.Pump();
    Check(a.State.Delivered && !a.State.Queued);
    Check(restarted.State.Inbox[0] is { Note: "Home now", Missed: false });
}

static void PairByShortCode()
{
    var lab = new Lab();
    using var sender = lab.Client("North");
    using var receiver = lab.Client("South");
    lab.Connect(sender);
    lab.Connect(receiver);
    Check(receiver.State.ShortCode == null);
    Check(SnowClient.IsShortCode("004012") && !SnowClient.IsShortCode("１２３４５６"));
    receiver.OpenPairing();
    var pin = receiver.State.ShortCode!;
    Check(SnowClient.IsShortCode(pin) && receiver.Code.Length == 65);
    lab[receiver].Link(false);
    Check(receiver.State.ShortCode == null && receiver.State.OpeningCode);
    lab[receiver].Link(true);
    Check(receiver.State.ShortCode == pin);

    Check(sender.Invite(pin));
    lab.Pump();
    Check(sender.State.FindingFriend && receiver.State.Requests.Count == 0);
    lab.Advance(.64);
    lab.Pump();
    Check(receiver.State.Requests.Count == 0);
    lab.Advance(.02);
    lab.Pump();
    Check(receiver.State.Requests.Single().Id == sender.Id);
    Check(sender.State.Friends.Count == 0 && receiver.State.Friends.Count == 0);
    receiver.Respond(sender.Id, true);
    lab.Pump();
    Check(sender.State.Friends.Single().Id == receiver.Id &&
        receiver.State.Friends.Single().Id == sender.Id);

    receiver.OpenPairing();
    string expiring = receiver.State.ShortCode!;
    Check(expiring != pin);
    lab.Advance(300);
    Check(receiver.State.ShortCode == null && !receiver.State.OpeningCode);
    Check(sender.Invite(expiring));
    lab.Pump();
    lab.Advance(4.1);
    Check(!sender.State.FindingFriend && sender.State.Status.Contains("Code not found"));
    Check(receiver.State.Friends.Single().Id == sender.Id);
}

var tests = new (string Label, Action Run)[]
{
    ("invite validation, duplicate requests, decline and retry", Invitations),
    ("six-digit pairing, connection recovery, explicit acceptance and expiry", PairByShortCode),
    ("strangers, pending consent and expired invitations", Consent),
    ("tamper protection, replay, Unicode and matched receipts", IntegrityAndReceipts),
    ("dropped packets, delivery timeout, presence and reconnect", TimeoutAndPresence),
    ("offline backlog, queued receipts, persisted inbox and live delivery after reconnect", MissedMail),
    ("graphemes, byte length, cooldown, inbox and request limits", Limits),
    ("profile restoration, removal and late packets", RestartAndRemoval)
};
foreach (var test in tests)
{
    try { test.Run(); }
    catch (Exception error)
    {
        Console.Error.WriteLine($"FAIL {test.Label}: {error.Message}");
        return 1;
    }
    Console.WriteLine($"PASS {test.Label}");
}
return 0;
