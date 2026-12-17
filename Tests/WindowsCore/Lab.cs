using SendSnow.Core;

// Clients run the shipping packet codec and state machine. Only time and the
// connection are simulated. Publish always returns before the peer can reply.
sealed class Lab : TimeProvider
{
    private readonly Dictionary<string, Port> ports = [];
    private readonly Queue<(Port Target, string? Address, byte[] Bytes)> queue = [];
    private readonly Dictionary<string, Queue<byte[]>> mailboxes = [];
    private readonly Queue<Action> receipts = [];
    private readonly HashSet<Alarm> timers = [];
    private DateTimeOffset now = new(2026, 12, 15, 12, 0, 0, TimeSpan.Zero);

    public SnowClient Client(string name) => Restore(new SnowProfile { Name = name });
    public SnowClient Restore(SnowProfile profile) => new(profile, () => new Port(this), this);
    public Port this[SnowClient client] => ports[client.Id];
    public int Count => queue.Count;
    public byte[] Take() => queue.Dequeue().Bytes;

    public void Connect(SnowClient client)
    {
        client.Connect();
        this[client].Link(true);
    }

    public void Pair(SnowClient a, SnowClient b)
    {
        if (!a.State.Connected) Connect(a);
        if (!b.State.Connected) Connect(b);
        a.Invite(b.Code);
        Pump();
        b.Respond(a.Id, true);
        Pump();
        if (!a.State.Friends.Any(f => f.Id == b.Id && f.Online) ||
            !b.State.Friends.Any(f => f.Id == a.Id && f.Online))
            throw new Exception("Pairing failed");
    }

    public void Enqueue(SnowClient recipient, byte[] packet) => queue.Enqueue((this[recipient], null, packet));
    public void Enqueue(Wire from, SnowClient to, string type, Guid? reply = null,
                        double age = 0, string token = "", Guid? id = null)
    {
        var letter = new Letter(type, "Guest", token, "", "", Wire.Stamp(now) - age,
            id ?? Guid.NewGuid(), reply);
        Enqueue(to, from.Seal(to.Id, letter));
    }

    public void Pump()
    {
        int count = 0;
        while (receipts.Count > 0 || queue.Count > 0)
        {
            if (++count > 500) throw new Exception("Unexpected relay feedback loop");
            if (receipts.TryDequeue(out var receipt)) receipt();
            else if (queue.TryDequeue(out var frame)) frame.Target.Deliver(frame.Address, frame.Bytes);
        }
    }

    public sealed class Port(Lab lab) : IRelay
    {
        private string id = "";
        private bool online;
        public string? PairingAddress { get; set; }
        public bool Writable { get; set; } = true;
        public event Action<bool>? Connection;
        public event Func<byte[], bool>? Packet;
        public event Action<string, byte[]>? PairingPacket;
        public event Action<string, bool>? PairingSubscription;
        public void Start(string peer) => lab.ports.Add(id = peer, this);
        public void Link(bool up)
        {
            online = up;
            Connection?.Invoke(up);
            if (!up) return;
            if (PairingAddress is { } address) PairingSubscription?.Invoke(address, true);
            if (!lab.mailboxes.TryGetValue(id, out var mailbox)) lab.mailboxes[id] = new();
            else while (mailbox.TryDequeue(out var packet)) lab.queue.Enqueue((this, null, packet));
        }
        public bool Publish(string peer, byte[] data, Action<bool>? onBrokerReceipt = null)
        {
            if (!online || !Writable) return false;
            if (onBrokerReceipt != null) lab.receipts.Enqueue(() => onBrokerReceipt(true));
            if (lab.ports.TryGetValue(peer, out var port) && port.online)
                lab.queue.Enqueue((port, null, data));
            else if (onBrokerReceipt != null && lab.mailboxes.TryGetValue(peer, out var mailbox))
                mailbox.Enqueue(data);
            else if (peer.StartsWith("pin:", StringComparison.Ordinal))
                foreach (var listener in lab.ports.Values.Where(p => p.online && p.PairingAddress == peer))
                    lab.queue.Enqueue((listener, peer, data));
            return true;
        }
        public void SetPairingAddress(string? address)
        {
            PairingAddress = address;
            if (online && address != null) PairingSubscription?.Invoke(address, true);
        }
        public void Deliver(string? address, byte[] bytes)
        {
            if (!online) return;
            if (address == null) Packet?.Invoke(bytes);
            else if (PairingAddress == address) PairingPacket?.Invoke(address, bytes);
        }
        public void Dispose()
        {
            online = false;
            lab.ports.Remove(id);
        }
    }

    public override DateTimeOffset GetUtcNow() => now;
    public override ITimer CreateTimer(TimerCallback callback, object? state, TimeSpan dueTime, TimeSpan period)
    {
        var timer = new Alarm(this, callback, state);
        timer.Change(dueTime, period);
        return timer;
    }

    public void Advance(double seconds)
    {
        var end = now.AddSeconds(seconds);
        while (timers.MinBy(timer => timer.Due) is { } next && next.Due <= end)
        {
            now = next.Due;
            next.Fire();
        }
        now = end;
    }

    private sealed class Alarm(Lab lab, TimerCallback callback, object? state) : ITimer
    {
        private TimeSpan repeat;
        public DateTimeOffset Due { get; private set; }
        public bool Change(TimeSpan delay, TimeSpan period)
        {
            lab.timers.Remove(this);
            repeat = period;
            if (delay < TimeSpan.Zero) return true;
            Due = lab.now + delay;
            lab.timers.Add(this);
            return true;
        }
        public void Fire()
        {
            if (repeat > TimeSpan.Zero) Due += repeat;
            else lab.timers.Remove(this);
            callback(state);
        }
        public void Dispose() => lab.timers.Remove(this);
        public ValueTask DisposeAsync() { Dispose(); return ValueTask.CompletedTask; }
    }
}
