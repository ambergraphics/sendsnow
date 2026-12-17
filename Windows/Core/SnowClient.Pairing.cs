using System.Globalization;
using System.Security.Cryptography;
using System.Text.Json;

namespace SendSnow.Core;

public sealed partial class SnowClient
{
    private static readonly TimeSpan PairingLifetime = TimeSpan.FromMinutes(5);
    private static readonly TimeSpan OfferLifetime = TimeSpan.FromSeconds(15);
    private const int OfferLimit = 8;
    private string? pairingCode;
    private bool pairingReady;
    private ITimer? pairingExpiry;
    private Lookup? lookup;
    private readonly Dictionary<string, IssuedOffer> issuedOffers = [];
    private readonly Queue<DateTimeOffset> knockBudget = [];

    private sealed record IssuedOffer(Guid Id, Guid Knock, DateTimeOffset Expires);

    private sealed class Lookup
    {
        public Guid Id { get; } = Guid.NewGuid();
        public (string Peer, Guid Offer)? Candidate { get; set; }
        public bool Collision { get; set; }
        public ITimer? Deadline { get; set; }
    }

    public static bool IsShortCode(string code) =>
        code.Length == 6 && code.All(char.IsAsciiDigit);

    public void OpenPairing()
    {
        lock (gate)
        {
            if (!connected || relay == null) return;
            string? oldCode = pairingCode;
            ClearPairing();
            string code;
            do
            {
                code = RandomNumberGenerator.GetInt32(1_000_000)
                    .ToString("D6", CultureInfo.InvariantCulture);
            } while (code == oldCode);
            pairingCode = code;
            pairingExpiry = clock.CreateTimer(_ =>
            {
                lock (gate)
                {
                    if (pairingCode != code) return;
                    ClearPairing();
                    Update("Friend code expired. Create a new code to share.");
                }
            }, null, PairingLifetime, Timeout.InfiniteTimeSpan);
            relay.SetPairingAddress(PairingAddress(code));
            Changed?.Invoke();
        }
    }

    public void ClosePairing()
    {
        lock (gate)
        {
            if (pairingCode == null) return;
            ClearPairing();
            Changed?.Invoke();
        }
    }

    private static string PairingAddress(string code) => "pin:" + code;

    private void ClearPairing()
    {
        pairingCode = null;
        pairingReady = false;
        pairingExpiry?.Dispose();
        pairingExpiry = null;
        issuedOffers.Clear();
        knockBudget.Clear();
        relay?.SetPairingAddress(null);
    }

    private void PairingSubscriptionChanged(string address, bool ready)
    {
        if (pairingCode == null || address != PairingAddress(pairingCode)) return;
        if (!ready)
        {
            ClearPairing();
            Update("Couldn’t make a friend code. Try again.");
            return;
        }
        pairingReady = true;
        Changed?.Invoke();
    }

    private bool FindFriend(string code)
    {
        if (code == pairingCode) { Update("That’s your friend code."); return false; }
        if (lookup != null) { Update("Still looking for your friend…"); return false; }
        var search = new Lookup();
        byte[] knock = JsonSerializer.SerializeToUtf8Bytes(new { peer = Id, id = search.Id });
        if (relay?.Publish(PairingAddress(code), knock) != true)
        {
            Update("Couldn’t look up that code. Please retry.");
            return false;
        }
        lookup = search;
        search.Deadline = clock.CreateTimer(_ =>
        {
            lock (gate)
            {
                if (lookup != search) return;
                CancelLookup();
                Update("Code not found. Ask your friend to open Add a friend and share a new code.");
            }
        }, null, TimeSpan.FromSeconds(4), Timeout.InfiniteTimeSpan);
        Update("Looking for your friend…");
        return true;
    }

    private void ReceiveKnock(string address, byte[] bytes)
    {
        if (!pairingReady || pairingCode == null || address != PairingAddress(pairingCode) ||
            bytes.Length is < 96 or > 160) return;
        var now = clock.GetUtcNow();
        while (knockBudget.TryPeek(out var attempted) && now - attempted >= OfferLifetime)
            knockBudget.Dequeue();
        if (knockBudget.Count >= OfferLimit) return;
        foreach (var entry in issuedOffers.Where(entry => entry.Value.Expires <= now).ToList())
            issuedOffers.Remove(entry.Key);

        try
        {
            using var doc = JsonDocument.Parse(bytes, new JsonDocumentOptions { MaxDepth = 2 });
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object ||
                !root.TryGetProperty("peer", out var peerValue) ||
                peerValue.ValueKind != JsonValueKind.String ||
                peerValue.GetString() is not { Length: 43 } peer ||
                !root.TryGetProperty("id", out var idValue) ||
                idValue.ValueKind != JsonValueKind.String ||
                !idValue.TryGetGuid(out var knock) || knock == Guid.Empty ||
                peer == Id || (issuedOffers.TryGetValue(peer, out var previous) && previous.Knock == knock)) return;

            knockBudget.Enqueue(now);
            if (!wire.IsPeer(peer)) return;
            var offer = Guid.NewGuid();
            if (Post("pair-offer", peer, ticket: offer, reply: knock))
                issuedOffers[peer] = new(offer, knock, now + OfferLifetime);
        }
        catch (JsonException)
        {
            // Invalid knock. Leave the pairing window active for the user.
        }
    }

    private bool ConsumeOffer(string peer, Letter message)
    {
        if (message.Token.Length != 0 ||
            !issuedOffers.TryGetValue(peer, out var issued) ||
            issued.Expires <= clock.GetUtcNow() || issued.Id != message.Reply) return false;
        issuedOffers.Remove(peer);
        return true;
    }

    private void ReceiveOffer(string peer, Letter message)
    {
        if (lookup is not { } search || message.Reply != search.Id ||
            message.Token.Length != 0 || message.Note.Length != 0 || message.Pet.Length != 0) return;
        if (search.Candidate is { } first)
        {
            if (first.Peer != peer) search.Collision = true;
            return;
        }
        search.Candidate = (peer, message.Id);
        search.Deadline?.Dispose();
        search.Deadline = clock.CreateTimer(_ =>
        {
            lock (gate)
            {
                if (lookup != search || search.Candidate is not { } found) return;
                CancelLookup();
                if (search.Collision)
                {
                    Update("More than one device has that code. Ask your friend for a new code.");
                    return;
                }
                SendInvitation(found.Peer, "", offer: found.Offer);
            }
        }, null, TimeSpan.FromMilliseconds(650), Timeout.InfiniteTimeSpan);
    }

    private void CancelLookup()
    {
        lookup?.Deadline?.Dispose();
        lookup = null;
    }
}
