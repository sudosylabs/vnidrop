namespace VniDrop.Core;

/// <summary>
/// Keeps a list of views in step with items by key. A view whose item is still present is
/// updated in place rather than replaced, so keyboard focus and screen-reader position on it
/// survive live refreshes. Only views whose items are gone are removed.
/// </summary>
public static class KeyedViews
{
    public static void Synchronize<TItem, TView>(
        IList<TView> views,
        IReadOnlyList<TItem> items,
        Func<TItem, string> itemKey,
        Func<TView, string?> viewKey,
        Func<TItem, TView> create,
        Action<TView, TItem> update)
    {
        var wanted = items.Select(itemKey).ToHashSet(StringComparer.Ordinal);
        for (var i = views.Count - 1; i >= 0; i--)
        {
            if (viewKey(views[i]) is not { } key || !wanted.Contains(key)) views.RemoveAt(i);
        }

        for (var i = 0; i < items.Count; i++)
        {
            var key = itemKey(items[i]);
            var existing = i;
            while (existing < views.Count && !StringComparer.Ordinal.Equals(viewKey(views[existing]), key)) existing++;
            if (existing == views.Count)
            {
                views.Insert(i, create(items[i]));
                continue;
            }
            if (existing != i)
            {
                var view = views[existing];
                views.RemoveAt(existing);
                views.Insert(i, view);
            }
            update(views[i], items[i]);
        }
    }
}
