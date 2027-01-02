namespace VniDrop.Core;

public static class WindowInteractionPolicy
{
    public static bool AllowsNavigation(bool ready, bool maintaining, bool closing) =>
        ready && !maintaining && !closing;

    /// <summary>Whether Ctrl+H may leave the current page. Stop is the only way out of a running receive, and leaving a
    /// share while it is prepared would cancel it.</summary>
    public static bool AllowsHistoryShortcut(bool navigable, bool dialogOpen, bool receiving, bool preparingShare) =>
        navigable && !dialogOpen && !receiving && !preparingShare;
}
