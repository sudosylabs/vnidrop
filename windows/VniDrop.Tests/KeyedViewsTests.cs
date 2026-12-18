using VniDrop.Core;
using Xunit;

namespace VniDrop.Tests;

public sealed class KeyedViewsTests
{
    // Like the real rows: the shell carries only its key; text and action come from update.
    private sealed class View(string key)
    {
        public string Key { get; } = key;
        public string? Text { get; set; }
        public Action? Click { get; set; }
        public int Updates { get; set; }
    }

    private static void Sync(List<View> views, params (string Key, string Text)[] items) =>
        KeyedViews.Synchronize(views, items, item => item.Key, view => view.Key,
            item => new View(item.Key),
            (view, item) => { view.Text = item.Text; view.Click = () => Opened = item.Key; view.Updates++; });

    private static string? Opened;

    [Fact]
    public void ANewViewIsFilledOnItsFirstAppearance()
    {
        var views = new List<View>();
        Sync(views, ("7", "Market day"));

        Assert.Equal("Market day", views[0].Text);
        views[0].Click!();
        Assert.Equal("7", Opened);
    }

    [Fact]
    public void EveryViewIsUpdatedExactlyOncePerPassIncludingInsertedAndMovedOnes()
    {
        var views = new List<View>();
        Sync(views, ("a", "A"), ("b", "B"));
        Sync(views, ("b", "B"), ("c", "C"), ("a", "A"));
        Sync(views, ("b", "B"), ("c", "C"), ("a", "A"));

        Assert.Equal(["b", "c", "a"], views.Select(view => view.Key));
        Assert.Equal([3, 2, 3], views.Select(view => view.Updates));
        Assert.All(views, view => Assert.NotNull(view.Text));
    }

    [Fact]
    public void AProgressTickUpdatesTheSameViewInsteadOfReplacingIt()
    {
        var views = new List<View>();
        Sync(views, ("7", "Sending 1 MB"), ("9", "Waiting"));
        var focused = views[0];

        Sync(views, ("7", "Sending 2 MB"), ("9", "Waiting"));

        Assert.Same(focused, views[0]);
        Assert.Equal("Sending 2 MB", focused.Text);
    }

    [Fact]
    public void FinishedItemsLeaveNewOnesArriveAndOrderFollowsTheItems()
    {
        var views = new List<View>();
        Sync(views, ("a", "A"), ("b", "B"), ("c", "C"));
        var c = views[2];

        Sync(views, ("c", "C"), ("d", "D"), ("a", "A"));

        Assert.Equal(["c", "d", "a"], views.Select(view => view.Key));
        Assert.Same(c, views[0]);
    }
}
