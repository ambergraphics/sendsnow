using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Org.BouncyCastle.Crypto;
using Org.BouncyCastle.Crypto.Parameters;
using Cipher = Org.BouncyCastle.Crypto.Modes.ChaCha20Poly1305;

namespace SendSnow.Core;

// Matches SnowHome.swift Letter. Foundation's default date encoding uses 2001, not Unix time.
internal sealed record Letter(string Type, string Name, string Token, string Note,
    string Pet, double Stamp, Guid Id, Guid? Reply = null, bool? Care = null);

internal sealed class Wire
{
    private static readonly DateTimeOffset Epoch = new(2001, 1, 1, 0, 0, 0, TimeSpan.Zero);
    internal static readonly TimeSpan SnowLifetime = TimeSpan.FromHours(24);
    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        RespectNullableAnnotations = true,
        RespectRequiredConstructorParameters = true,
        MaxDepth = 4
    };

    private readonly X25519PrivateKeyParameters key;
    private readonly byte[] publicKey;
    internal string Id { get; }
    internal string Token { get; }
    internal string Code => Id + Token;
    internal static double Stamp(DateTimeOffset now) => (now - Epoch).TotalSeconds;

    internal Wire(SnowProfile profile)
    {
        if (profile.PrivateKey is not { Length: 32 } || profile.Token is not { Length: 16 })
            throw new InvalidDataException("Invalid SendSnow profile.");
        key = new X25519PrivateKeyParameters(profile.PrivateKey, 0);
        publicKey = key.GeneratePublicKey().GetEncoded();
        Id = Encode(publicKey);
        Token = Encode(profile.Token);
    }

    private static string Encode(byte[] data) =>
        Convert.ToBase64String(data).Replace('+', '-').Replace('/', '_').TrimEnd('=');

    private static bool Decode(string input, int length, out byte[] value)
    {
        value = new byte[length];
        string padded = input.Replace('-', '+').Replace('_', '/').PadRight((input.Length + 3) / 4 * 4, '=');
        return Convert.TryFromBase64String(padded, value, out int len) && len == length && Encode(value) == input;
    }

    internal bool IsInvite(string code) =>
        code.Length == 65 && IsPeer(code[..43]) && Decode(code[43..], 16, out _);

    internal bool IsPeer(string id)
    {
        if (id.Length != 43 || id == Id || !Decode(id, 32, out var raw)) return false;
        // A public key encoding has the top bit clear. Reject low-order points too.
        if ((raw[31] & 128) != 0) return false;
        try
        {
            var check = Derive(raw, Id);
            CryptographicOperations.ZeroMemory(check);
            return true;
        }
        catch (InvalidOperationException) { return false; }
    }

    private byte[] Derive(byte[] other, string sender)
    {
        var secret = new byte[32];
        try
        {
            key.GenerateSecret(new X25519PublicKeyParameters(other, 0), secret, 0);
            return HKDF.DeriveKey(HashAlgorithmName.SHA256, secret, 32,
                "SendSnow/v1"u8.ToArray(), Encoding.ASCII.GetBytes(sender));
        }
        finally { CryptographicOperations.ZeroMemory(secret); }
    }

    private byte[] Crypt(bool encrypt, byte[] other, string sender, byte[] nonce, byte[] body)
    {
        var session = Derive(other, sender);
        try
        {
            var cipher = new Cipher();
            cipher.Init(encrypt, new AeadParameters(new KeyParameter(session), 128, nonce));
            var output = new byte[cipher.GetOutputSize(body.Length)];
            int written = cipher.ProcessBytes(body, 0, body.Length, output, 0);
            cipher.DoFinal(output, written);
            return output;
        }
        finally { CryptographicOperations.ZeroMemory(session); }
    }

    // CryptoKit's combined representation is nonce (12), ciphertext, tag (16).
    internal byte[] Seal(string peer, Letter letter)
    {
        if (!Decode(peer, 32, out var other)) throw new ArgumentException("Invalid peer.");
        var nonce = RandomNumberGenerator.GetBytes(12);
        var plain = JsonSerializer.SerializeToUtf8Bytes(letter, Json);
        var body = Crypt(true, other, Id, nonce, plain);
        return [.. publicKey, .. nonce, .. body];
    }

    internal (string Sender, Letter Message)? Open(byte[] data, DateTimeOffset now)
    {
        if (data.Length is <= 60 or >= 4096 || (data[31] & 128) != 0) return null;
        byte[] other = data[..32];
        string sender = Encode(other);
        if (sender == Id) return null;
        try
        {
            var plain = Crypt(false, other, sender, data[32..44], data[44..]);
            var letter = JsonSerializer.Deserialize<Letter>(plain, Json);
            if (letter == null || !double.IsFinite(letter.Stamp) || letter.Id == Guid.Empty) return null;
            double age = Stamp(now) - letter.Stamp;
            if (age <= -90 || age >= (letter.Type == "snow" ? SnowLifetime.TotalSeconds : 90)) return null;
            return (sender, letter);
        }
        catch (Exception e) when (e is InvalidCipherTextException or InvalidOperationException
            or ArgumentException or JsonException or CryptoException) { return null; }
    }

    // Swift strings count grapheme clusters, including emoji sequences.
    internal static string Clean(string value, int limit)
    {
        var elements = StringInfo.GetTextElementEnumerator(value);
        int end = 0;
        while (limit-- > 0 && elements.MoveNext())
            end = elements.ElementIndex + elements.GetTextElement().Length;
        var text = new StringBuilder(end);
        foreach (Rune r in value.AsSpan(0, end).EnumerateRunes())
        {
            if (Rune.IsControl(r) || r.Value is >= 0x202a and <= 0x202e or >= 0x2066 and <= 0x2069)
                text.Append(' ');
            else text.Append(r.ToString());
        }
        return text.ToString().Trim();
    }
}
