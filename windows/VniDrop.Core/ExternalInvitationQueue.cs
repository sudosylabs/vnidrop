namespace VniDrop.Core;

/// <summary>
/// Invitation files opened from outside the app, in the order they arrived. A file leaves
/// the queue only once the window has taken it (the person sees its review, its error, or
/// dismissed it) or it could not be read. Navigating to it is not taking it: while the page
/// inspects the first file, a second one waits instead of replacing it.
/// </summary>
public sealed class ExternalInvitationQueue
{
    private readonly Queue<string> pending;
    private bool draining;

    public ExternalInvitationQueue(IEnumerable<string> initial) => pending = new(initial);

    // Keep an invalid invitation visible until its error is dismissed or the page is left.
    public static bool CanReplacePage(bool available, bool picking, bool inspecting, bool errorVisible) =>
        available && !picking && !inspecting && !errorVisible;

    public int Count => pending.Count;

    public void Enqueue(string path) => pending.Enqueue(path);

    /// <summary>
    /// Opens waiting invitations while <paramref name="canShow"/> allows. A read failure is
    /// reported and dropped, since retrying an unreadable file cannot succeed. <paramref name="show"/>
    /// completes once the window has taken the invitation, with false when it could not show it;
    /// a file not taken stays first in line for the next call.
    /// </summary>
    public async Task DrainAsync(
        Func<bool> canShow,
        Func<string, Task<string>> read,
        Func<string, Task<bool>> show,
        Action<Exception> report)
    {
        if (draining) return;
        draining = true;
        try
        {
            while (pending.TryPeek(out var path) && canShow())
            {
                string text;
                try { text = await read(path); }
                catch (Exception ex)
                {
                    pending.Dequeue();
                    report(ex);
                    continue;
                }
                // The window can change while the file is read; check again before showing.
                if (!canShow()) return;
                if (!await show(text)) return;
                pending.Dequeue();
            }
        }
        finally { draining = false; }
    }
}
