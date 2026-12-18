namespace VniDrop.Core;

/// <summary>
/// Invitation files opened from outside the app, in the order they arrived. A file leaves
/// the queue only once it has been shown or could not be read: while the window is busy with
/// something the person has to finish first, it waits instead of replacing that work.
/// </summary>
public sealed class ExternalInvitationQueue
{
    private readonly Queue<string> pending;
    private bool draining;

    public ExternalInvitationQueue(IEnumerable<string> initial) => pending = new(initial);

    public int Count => pending.Count;

    public void Enqueue(string path) => pending.Enqueue(path);

    /// <summary>
    /// Opens waiting invitations while <paramref name="canShow"/> allows. A read failure is
    /// reported and dropped, since retrying an unreadable file cannot succeed; a file that
    /// cannot be shown yet stays first in line for the next call.
    /// </summary>
    public async Task DrainAsync(
        Func<bool> canShow,
        Func<string, Task<string>> read,
        Func<string, Task> show,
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
                pending.Dequeue();
                await show(text);
            }
        }
        finally { draining = false; }
    }
}
