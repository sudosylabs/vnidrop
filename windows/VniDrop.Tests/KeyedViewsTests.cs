using VniDrop.Core;
using Xunit;

namespace VniDrop.Tests;

public sealed class KeyedViewsTests
{
    private sealed class View(string key, string text)
    {
        public string Key { get; } = key;
        public string Text { get; set; } = text;
    }

    private static void Sync(List<View> views, params (string Key, string Text)[] items) =>
        KeyedViews.Synchronize(views, items, item => item.Key, view => view.Key,
            item => new View(item.Key, item.Text), (view, item) => view.Text = item.Text);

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
