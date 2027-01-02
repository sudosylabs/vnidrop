using VniDrop.Core;
using Xunit;

namespace VniDrop.Tests;

public sealed class ExternalInvitationQueueTests
{
    [Fact]
    public async Task PickerAndUndismissedInspectionErrorKeepTheNextFileQueued()
    {
        var queue = new ExternalInvitationQueue(["Next.vnd"]);
        var picking = true;
        var error = false;
        var shown = new List<string>();
        Task Drain() => queue.DrainAsync(
            () => ExternalInvitationQueue.CanReplacePage(true, picking, false, error),
            Task.FromResult, text => { shown.Add(text); return Task.FromResult(true); }, _ => { });

        await Drain();
        Assert.Empty(shown);
        picking = false;
        error = true;
        await Drain();
        Assert.Empty(shown);
        error = false;
        await Drain();
        Assert.Equal(["Next.vnd"], shown);
    }

    [Fact]
    public async Task AnInvitationWaitsWhileTheWindowIsBusyAndOpensLater()
    {
        var queue = new ExternalInvitationQueue(["Market day.vnd"]);
        var shown = new List<string>();
        var busy = true;

        await queue.DrainAsync(() => !busy, path => Task.FromResult("ticket:" + path), text => { shown.Add(text); return Task.FromResult(true); }, _ => { });
        Assert.Empty(shown);
        Assert.Equal(1, queue.Count);

        busy = false;
        await queue.DrainAsync(() => !busy, path => Task.FromResult("ticket:" + path), text => { shown.Add(text); return Task.FromResult(true); }, _ => { });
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
            text => { shown.Add(text); return Task.FromResult(true); },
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
        await queue.DrainAsync(() => checks++ == 0, Task.FromResult, _ => { shown++; return Task.FromResult(true); }, _ => { });

        Assert.Equal(0, shown);
        Assert.Equal(1, queue.Count);
    }

    // The window navigates at once but takes the invitation only when its review is shown.
    [Fact]
    public async Task ASecondInvitationWaitsUntilTheFirstIsTakenAndDoesNotReplaceIt()
    {
        var queue = new ExternalInvitationQueue(["Market day.vnd", "Site notes.vnd"]);
        var onPage = new List<string>();
        var taken = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var reviewing = false;

        var drain = queue.DrainAsync(
            () => !reviewing,
            async path => { await Task.Yield(); return path; },
            text => { onPage.Add(text); return taken.Task; },
            _ => { });
        await Task.Delay(20);
        Assert.Equal(["Market day.vnd"], onPage);
        Assert.Equal(2, queue.Count);

        reviewing = true;
        taken.SetResult(true);
        await drain;

        Assert.Equal(["Market day.vnd"], onPage);
        Assert.Equal(1, queue.Count);
    }

    [Fact]
    public async Task AnInvitationTheWindowCouldNotShowStaysFirstInLine()
    {
        var queue = new ExternalInvitationQueue(["Market day.vnd", "Site notes.vnd"]);
        var attempts = new List<string>();
        var accept = false;

        Task<bool> Show(string text) { attempts.Add(text); return Task.FromResult(accept); }
        await queue.DrainAsync(() => true, Task.FromResult, Show, _ => { });
        Assert.Equal(["Market day.vnd"], attempts);
        Assert.Equal(2, queue.Count);

        accept = true;
        await queue.DrainAsync(() => true, Task.FromResult, Show, _ => { });
        Assert.Equal(["Market day.vnd", "Market day.vnd", "Site notes.vnd"], attempts);
        Assert.Equal(0, queue.Count);
    }

    [Fact]
    public async Task AnInvitationArrivingWhileOneIsBeingTakenJoinsTheQueue()
    {
        var queue = new ExternalInvitationQueue(["Market day.vnd"]);
        var taken = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var shown = new List<string>();
        Task<bool> Show(string text) { shown.Add(text); return text == "Market day.vnd" ? taken.Task : Task.FromResult(true); }

        var first = queue.DrainAsync(() => true, Task.FromResult, Show, _ => { });
        queue.Enqueue("Invoice sample.vnd");
        // A drain already running owns the queue; a second call returns without showing.
        await queue.DrainAsync(() => true, Task.FromResult, Show, _ => { });
        Assert.Equal(["Market day.vnd"], shown);

        taken.SetResult(true);
        await first;
        Assert.Equal(["Market day.vnd", "Invoice sample.vnd"], shown);
        Assert.Equal(0, queue.Count);
    }
}
