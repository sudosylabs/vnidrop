using VniDrop.Native;

namespace VniDrop.Core;

public enum LastSeenDay
{
    Today,
    Yesterday,
    Earlier,
}

/// Home lists only the most recently seen saved devices; the full list lives in Settings.
public static class HomeDevices
{
    public const int Limit = 3;

    public static IReadOnlyList<SavedDevice> Recent(IEnumerable<SavedDevice> devices) => devices
        .OrderByDescending(device => device.lastAuthenticatedAt ?? device.createdAt)
        .ThenBy(device => device.endpointId, StringComparer.Ordinal)
        .Take(Limit)
        .ToArray();

    public static LastSeenDay Day(DateTime seen, DateTime today) =>
        (today.Date - seen.Date).Days switch
        {
            <= 0 => LastSeenDay.Today,
            1 => LastSeenDay.Yesterday,
            _ => LastSeenDay.Earlier,
        };
}
