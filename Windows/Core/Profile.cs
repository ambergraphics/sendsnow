using System.Security.Cryptography;

namespace SendSnow.Core;

public sealed record Friend(string Id, string Name, bool Online);
public sealed record Gift(string SenderId, string Name, string Note, bool Maple, DateTimeOffset ReceivedAt,
    Guid Id = default, bool Missed = false);
public sealed record SnowState(bool Connected, bool Connecting, bool Sending, bool Delivered, string Status,
    IReadOnlyList<Friend> Friends, IReadOnlyList<Friend> Requests, IReadOnlyList<Gift> Inbox,
    string? ShortCode, bool OpeningCode, bool FindingFriend, bool Queued = false);

public sealed class SnowProfile
{
    public string Name { get; set; } = "Snow friend";
    public byte[] PrivateKey { get; init; } = RandomNumberGenerator.GetBytes(32);
    public byte[] Token { get; init; } = RandomNumberGenerator.GetBytes(16);
    public List<Friend> Friends { get; set; } = [];
    public List<Gift> Inbox { get; set; } = [];
}
