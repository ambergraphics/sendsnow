using System;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using SendSnow.Core;

namespace SendSnow.Desktop;

// The inbox and connection preference use the same per-user protection as the profile.
// Profiles from 0.1.2 stored only Snowfall, which always placed snow above apps.
internal sealed record Settings(SnowProfile Profile, bool AutoConnect = true,
    bool Snowfall = false, int Intensity = 35, string? SelectedId = null, DateTimeOffset LastRead = default,
    bool SnowOverApps = true, bool UseLowPowerSnow = false, bool MapleVisible = false,
    double MapleX = .83, double MapleY = 1, MapleCare LastMapleCare = MapleCare.None)
{
    private static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SendSnow");
    private static readonly string Location = Path.Combine(Folder, "profile.dat");

    internal static Settings Load()
    {
        if (!File.Exists(Location))
        {
            var initial = new Settings(new SnowProfile());
            initial.Save(); // Persist the key before offering to share an invite.
            return initial;
        }
        byte[] raw = ProtectedData.Unprotect(File.ReadAllBytes(Location), null, DataProtectionScope.CurrentUser);
        try
        {
            var settings = JsonSerializer.Deserialize<Settings>(raw);
            if (settings?.Profile is not { Name: not null, Friends: not null, Inbox: not null })
                throw new InvalidDataException("This profile is incomplete.");
            return settings;
        }
        finally { CryptographicOperations.ZeroMemory(raw); }
    }

    internal void Save()
    {
        Directory.CreateDirectory(Folder);
        byte[] raw = JsonSerializer.SerializeToUtf8Bytes(this);
        string staging = Path.Combine(Folder, "profile.tmp");
        try
        {
            var encrypted = ProtectedData.Protect(raw, null, DataProtectionScope.CurrentUser);
            File.WriteAllBytes(staging, encrypted);
            File.Move(staging, Location, true);
        }
        finally { CryptographicOperations.ZeroMemory(raw); }
    }
}
