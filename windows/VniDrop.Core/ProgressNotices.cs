namespace VniDrop.Core;

public sealed record ProgressNoticeChanges(
    IReadOnlyList<RunningReceive> Show,
    IReadOnlyList<RunningReceive> Update,
    IReadOnlyList<string> Remove);

/// <summary>
/// Decides which receives have a progress notification. One appears once per receive, after it has run
/// behind the window for a moment, and then follows the receive to its end even if the window returns:
/// showing it again would pop up at every window switch.
/// </summary>
public sealed class ProgressNotices
{
    public static readonly TimeSpan Delay = TimeSpan.FromSeconds(2);

    private readonly Dictionary<string, Entry> entries = new(StringComparer.Ordinal);

    public ProgressNoticeChanges Update(IReadOnlyList<RunningReceive> receives, bool allowed, bool background, DateTimeOffset now)
    {
        var show = new List<RunningReceive>();
        var update = new List<RunningReceive>();
        var running = receives.Select(receive => receive.Id).ToHashSet(StringComparer.Ordinal);
        var remove = entries.Where(entry => entry.Value.Visible && (!allowed || !running.Contains(entry.Key)))
            .Select(entry => entry.Key).ToArray();
        foreach (var id in entries.Keys.Where(id => !allowed || !running.Contains(id)).ToArray()) entries.Remove(id);
        if (!allowed) return new([], [], remove);

        foreach (var receive in receives)
        {
            if (receive.Fraction is null) continue;
            if (!entries.TryGetValue(receive.Id, out var entry)) entries.Add(receive.Id, entry = new());
            if (entry.Shown)
            {
                if (!entry.Visible || entry.Bytes == receive.Bytes) continue;
                entry.Bytes = receive.Bytes;
                update.Add(receive);
                continue;
            }
            if (!background) { entry.BehindSince = null; continue; }
            entry.BehindSince ??= now;
            if (now - entry.BehindSince < Delay) continue;
            entry.Shown = entry.Visible = true;
            entry.Bytes = receive.Bytes;
            show.Add(receive);
        }
        return new(show, update, remove);
    }

    /// <summary>The person closed it, or Windows did. It stays closed for this receive.</summary>
    public void Dismissed(string id)
    {
        if (entries.TryGetValue(id, out var entry)) entry.Visible = false;
    }

    private sealed class Entry
    {
        public DateTimeOffset? BehindSince;
        public bool Shown;
        public bool Visible;
        public ulong Bytes;
    }
}
