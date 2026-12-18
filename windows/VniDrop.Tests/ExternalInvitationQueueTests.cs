using VniDrop.Core;
using Xunit;

namespace VniDrop.Tests;

public sealed class ExternalInvitationQueueTests
{
    [Fact]
    public async Task AnInvitationWaitsWhileTheWindowIsBusyAndOpensLater()
    {
        var queue = new ExternalInvitationQueue(["Market day.vnd"]);
        var shown = new List<string>();
        var busy = true;

        await queue.DrainAsync(() => !busy, path => Task.FromResult("ticket:" + path), text => { shown.Add(text); return Task.CompletedTask; }, _ => { });
        Assert.Empty(shown);
        Assert.Equal(1, queue.Count);

        busy = false;
        await queue.DrainAsync(() => !busy, path => Task.FromResult("ticket:" + path), text => { shown.Add(text); return Task.CompletedTask; }, _ => { });
        Assert.Equal(["ticket:Market day.vnd"], shown);
        Assert.Equal(0, queue.Count);
    }

    [Fact]
    public async Task AnUnreadableFileIsReportedOnceAndDoesNotBlockTheNext()
    {
        var queue = new ExternalInvitationQueue(["Broken.vnd", "Site notes.vnd"]);
        var shown = new List<string>();
        var reported = new List<string>();

        await queue.DrainAsync(
            () => true,
            path => path == "Broken.vnd" ? throw new InvalidDataException("not an invitation") : Task.FromResult(path),
            text => { shown.Add(text); return Task.CompletedTask; },
            ex => reported.Add(ex.Message));

        Assert.Equal(["not an invitation"], reported);
        Assert.Equal(["Site notes.vnd"], shown);
    }

    [Fact]
    public async Task AWindowThatBecomesBusyWhileReadingKeepsTheInvitation()
    {
        var queue = new ExternalInvitationQueue(["Invoice sample.vnd"]);
        var checks = 0;
        var shown = 0;

        // Free when the read starts, busy (a dialog opened) once it ends.
        await queue.DrainAsync(() => checks++ == 0, Task.FromResult, _ => { shown++; return Task.CompletedTask; }, _ => { });

        Assert.Equal(0, shown);
        Assert.Equal(1, queue.Count);
    }
}
