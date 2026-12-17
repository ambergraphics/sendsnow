using System.Text;

namespace SendSnow.Core;

// Shared by the Windows application and the Mac interoperability test. All
// operations serialize against the same state, including reconnects and acks.
public sealed partial class SnowClient : IDisposable
{
    private const int InboxLimit = 100;
    private readonly object gate = new();
    private readonly Func<IRelay> makeRelay;
    private readonly TimeProvider clock;
    private readonly Wire wire;
    private readonly SnowProfile profile;
    private readonly List<Friend> friends;
    private readonly List<Friend> requests = [];
    private readonly List<Gift> inbox;
    private readonly Dictionary<string, DateTimeOffset> lastSeen = new(), lastBall = new(), invitations = new();
    private readonly Dictionary<Guid, DateTimeOffset> seen = new();
    private IRelay? relay;
    private ITimer? pulse, ackTimer;
    private (string Target, Guid Id, bool BrokerAccepted)? pending;
    private bool connected, delivered, queued;
    private string status = "Go online to exchange snowballs.";
    private DateTimeOffset nextThrow;
    private DateTimeOffset connectedSince;
    private bool disposed;

    public event Action? Changed;
    public event Action<Gift>? Arrived;
    public event Action<Friend>? Requested;
    public string Code => wire.Code;
    public string Id => wire.Id;

    public SnowClient(SnowProfile profile) : this(profile, () => new SnowRelay(profile.PrivateKey), TimeProvider.System) { }

    internal SnowClient(SnowProfile profile, Func<IRelay> factory, TimeProvider time)
    {
        wire = new Wire(profile);
        this.profile = profile;
        makeRelay = factory;
        clock = time;
        friends = profile.Friends.Where(p => wire.IsPeer(p.Id)).DistinctBy(p => p.Id)
            .Select(f => f with { Online = false }).ToList();
        inbox = profile.Inbox.Take(InboxLimit).ToList();
    }

    public SnowState State
    {
        get
        {
            lock (gate) return new(connected, relay != null && !connected, pending != null, delivered,
                status, friends.ToArray(), requests.ToArray(), inbox.ToArray(),
                pairingReady ? pairingCode : null, pairingCode != null && !pairingReady, lookup != null, queued);
        }
    }

    public SnowProfile Export()
    {
        lock (gate) return new SnowProfile
        {
            Name = profile.Name, Token = profile.Token.ToArray(), PrivateKey = profile.PrivateKey.ToArray(),
            Friends = friends.Select(f => f with { Online = false }).ToList(), Inbox = inbox.ToList()
        };
    }

    public void Rename(string name)
    {
        lock (gate) profile.Name = Wire.Clean(name, 20);
    }

    public string Name { get { lock (gate) return profile.Name; } }

    public void RefreshPresence()
    {
        lock (gate) { if (connected) CheckIn(); }
    }

    public void Connect()
    {
        lock (gate)
        {
            ObjectDisposedException.ThrowIf(disposed, this);
            if (relay != null) return;
            status = "Connecting…";
            IRelay session = relay = makeRelay();
            session.Connection += ready =>
            {
                lock (gate)
                {
                    if (relay != session) return;
                    if (ready)
                    {
                        connected = true;
                        connectedSince = clock.GetUtcNow();
                        status = "You’re online.";
                        CheckIn();
                    }
                    else Reset("Reconnecting…");
                    Changed?.Invoke();
                }
            };
            session.Packet += bytes =>
            {
                lock (gate)
                {
                    if (!connected || relay != session) return false;
                    Receive(bytes);
                    return true;
                }
            };
            session.PairingPacket += (address, bytes) =>
            {
                lock (gate)
                {
                    if (connected && relay == session) ReceiveKnock(address, bytes);
                }
            };
            session.PairingSubscription += (address, ready) =>
            {
                lock (gate)
                {
                    if (connected && relay == session) PairingSubscriptionChanged(address, ready);
                }
            };
            var interval = TimeSpan.FromSeconds(25);
            pulse = clock.CreateTimer(_ =>
            {
                lock (gate) { if (connected && relay == session) CheckIn(); }
            }, null, interval, interval);
            session.Start(Id);
            Changed?.Invoke();
        }
    }

    private void CheckIn()
    {
        bool updated = false;
        for (int i = 0; i < friends.Count; i++)
        {
            var f = friends[i];
            if (f.Online && clock.GetUtcNow() - lastSeen.GetValueOrDefault(f.Id) > TimeSpan.FromSeconds(55))
            {
                friends[i] = f with { Online = false };
                updated = true;
            }
            Post("ping", f.Id);
        }
        if (updated) Changed?.Invoke();
    }

    private void Reset(string message)
    {
        connected = false;
        delivered = false;
        queued = pending is { BrokerAccepted: true };
        status = queued ? "Snowball queued. " + message :
            pending == null ? message : "Delivery unconfirmed. " + message;
        CancelPending();
        CancelLookup();
        pairingReady = false;
        issuedOffers.Clear();
        lastSeen.Clear();
        for (int i = 0; i < friends.Count; i++) friends[i] = friends[i] with { Online = false };
    }

    public void Disconnect()
    {
        IRelay? old;
        lock (gate)
        {
            old = relay;
            foreach (var friend in friends.Where(f => f.Online)) Post("away", friend.Id);
            ClearPairing();
            relay = null;
            pulse?.Dispose();
            pulse = null;
            Reset("You’re offline. Missed mail will appear when you’re back.");
            if (!disposed) Changed?.Invoke();
        }
        old?.Dispose();
    }

    public void Dispose()
    {
        lock (gate) disposed = true;
        Disconnect();
    }

    private void Update(string message)
    {
        status = message;
        Changed?.Invoke();
    }

    public bool Invite(string raw)
    {
        lock (gate)
        {
            var code = raw.Trim();
            if (!connected) { Update("Go online to add a friend."); return false; }
            if (IsShortCode(code)) return FindFriend(code);
            if (!wire.IsInvite(code)) { Update("Paste a valid code from another device."); return false; }
            return SendInvitation(code[..43], code[43..]);
        }
    }

    private bool SendInvitation(string peer, string token, Guid? offer = null)
    {
        if (friends.Any(f => f.Id == peer)) { Update("Already friends!"); return false; }
        var now = clock.GetUtcNow();
        foreach (var item in invitations.Where(p => now - p.Value > TimeSpan.FromMinutes(10)).ToList())
            invitations.Remove(item.Key);
        invitations[peer] = now;
        if (!Post("invite", peer, token: token, reply: offer))
        {
            invitations.Remove(peer);
            Update("Couldn’t send the invite. Please retry.");
            return false;
        }
        Update("Invite sent. Keep both apps open until your friend accepts.");
        return true;
    }

    public void Respond(string id, bool accept)
    {
        lock (gate)
        {
            var request = requests.Find(f => f.Id == id);
            if (request == null) return;
            if (!connected || !Post(accept ? "accept" : "decline", id))
            {
                Update("Go online to reply.");
                return;
            }
            requests.Remove(request);
            if (accept) Save(request);
            Update(accept ? $"You and {request.Name} are friends!" : "Invite declined.");
        }
    }

    private void Save(Friend friend)
    {
        if (friends.All(f => f.Id != friend.Id)) friends.Add(friend);
        requests.RemoveAll(f => f.Id == friend.Id);
        invitations.Remove(friend.Id);
        lastSeen[friend.Id] = clock.GetUtcNow();
    }

    public void Remove(string id)
    {
        lock (gate)
        {
            if (!friends.Any(f => f.Id == id)) return;
            Post("remove", id);
            Forget(id);
            Update("Friend removed.");
        }
    }

    private void Forget(string peer)
    {
        friends.RemoveAll(f => f.Id == peer);
        invitations.Remove(peer);
        lastSeen.Remove(peer);
        lastBall.Remove(peer);
        if (pending?.Target == peer) CancelPending();
    }

    public void Send(string id, string note)
    {
        lock (gate)
        {
            if (pending != null) return;
            delivered = queued = false;
            var friend = friends.Find(f => f.Id == id);
            if (!connected || friend == null) { Update("Go online and select a friend."); return; }
            var clean = Wire.Clean(note, 120);
            if (Encoding.UTF8.GetByteCount(clean) > 800) { Update("Try a shorter note."); return; }
            // The Mac accepts at most one snowball from a friend per second.
            if (clock.GetUtcNow() < nextThrow) { Update("Give it a second, then send again."); return; }

            Guid ticket = Guid.NewGuid();
            pending = (id, ticket, false);
            if (!Post("snow", id, note: clean, ticket: ticket, onBrokerReceipt: accepted => BrokerReceipt(ticket, accepted)))
            {
                CancelPending();
                Update("Couldn’t send. Please retry.");
                return;
            }
            nextThrow = clock.GetUtcNow().AddSeconds(1.1);
            ackTimer = clock.CreateTimer(_ =>
            {
                lock (gate)
                {
                    if (pending is not { } current || current.Id != ticket) return;
                    CancelPending();
                    queued = current.BrokerAccepted;
                    Update(queued ? $"Snowball queued for {friend.Name}." : "Delivery unconfirmed. Please retry.");
                }
            }, null, TimeSpan.FromSeconds(10), Timeout.InfiniteTimeSpan);
            Update($"Flying to {friend.Name}…");
        }
    }

    private void BrokerReceipt(Guid ticket, bool accepted)
    {
        lock (gate)
        {
            if (pending is not { } current || current.Id != ticket) return;
            if (accepted && friends.Any(f => f.Id == current.Target && f.Online))
            {
                pending = (current.Target, current.Id, true);
                return;
            }
            CancelPending();
            queued = accepted;
            Update(accepted ? "Snowball queued for when your friend returns." : "Couldn’t send. Please retry.");
        }
    }

    private void CancelPending()
    {
        pending = null;
        ackTimer?.Dispose();
        ackTimer = null;
    }

    private bool Post(string type, string peer, string token = "", string note = "",
                      Guid? ticket = null, Guid? reply = null, Action<bool>? onBrokerReceipt = null)
    {
        if (!connected || relay == null) return false;
        var name = Wire.Clean(profile.Name, 20);
        if (name.Length == 0 || Encoding.UTF8.GetByteCount(name) > 200) name = "Snow friend";
        var letter = new Letter(type, name, token, note, type == "snow" ? "Maple" : "",
            Wire.Stamp(clock.GetUtcNow()), ticket ?? Guid.NewGuid(), reply);
        byte[] packet = wire.Seal(peer, letter);
        return packet.Length + 80 < 4096 && relay.Publish(peer, packet, onBrokerReceipt);
    }

    private void Receive(byte[] data)
    {
        var now = clock.GetUtcNow();
        if (wire.Open(data, now) is not { } packet) return;
        var (peer, msg) = packet;
        if (msg.Type == "snow" && inbox.Any(g => g.SenderId == peer && g.Id == msg.Id))
        {
            if (friends.Any(f => f.Id == peer)) Post("ack", peer, reply: msg.Id);
            return;
        }
        if (seen.ContainsKey(msg.Id)) return;
        foreach (var item in seen.Where(p => now - p.Value > TimeSpan.FromSeconds(180)).ToList())
            seen.Remove(item.Key);
        if (seen.Count >= 1500) return;
        seen[msg.Id] = now;

        if (msg.Type == "pair-offer")
        {
            ReceiveOffer(peer, msg);
            return;
        }
        string name = Wire.Clean(msg.Name, 20);
        if (name.Length == 0) name = "Snow friend";
        var f = new Friend(peer, name, true);
        int index = friends.FindIndex(p => p.Id == peer);
        if (msg.Type == "invite" && (msg.Token == wire.Token || ConsumeOffer(peer, msg)))
        {
            if (index >= 0) Post("accept", peer);
            else if (requests.Count < 20 && requests.All(p => p.Id != peer))
            {
                requests.Add(f);
                Update($"{name} wants to be friends.");
                Requested?.Invoke(f);
            }
            return;
        }
        if (msg.Type is "accept" or "decline" && invitations.Remove(peer, out var invited) &&
            now - invited < TimeSpan.FromMinutes(10))
        {
            if (msg.Type == "accept") Save(f);
            Update(msg.Type == "accept" ? $"You and {name} are friends!" : "Invite declined.");
            return;
        }
        if (index < 0) return;
        if (msg.Type == "away")
        {
            if (msg.Stamp < Wire.Stamp(connectedSince) || !friends[index].Online) return;
            friends[index] = friends[index] with { Online = false };
            lastSeen.Remove(peer);
            Changed?.Invoke();
            return;
        }
        bool missed = msg.Type == "snow" && msg.Stamp < Wire.Stamp(connectedSince);
        bool changed = !missed && friends[index] != f;
        if (!missed)
        {
            friends[index] = f;
            lastSeen[peer] = now;
        }
        switch (msg.Type)
        {
            case "ping":
                Post("pong", peer);
                break;
            case "remove":
                Forget(peer);
                Update("Friend removed.");
                return;
            case "snow":
                if (!missed && now - lastBall.GetValueOrDefault(peer) < TimeSpan.FromSeconds(1)) break;
                if (!missed) lastBall[peer] = now;
                var gift = new Gift(peer, name, Wire.Clean(msg.Note, 120), msg.Pet == "Maple", now, msg.Id, missed);
                inbox.Insert(0, gift);
                if (inbox.Count > InboxLimit) inbox.RemoveAt(inbox.Count - 1);
                Post("ack", peer, reply: msg.Id);
                Arrived?.Invoke(gift);
                Update(missed ? "Missed mail is waiting in your inbox." : $"Snowball from {name}!");
                return;
            case "ack" when pending is { } p && p.Target == peer && p.Id == msg.Reply:
                CancelPending();
                delivered = true;
                Update($"Delivered to {name}!");
                return;
        }
        if (changed) Changed?.Invoke();
    }
}
