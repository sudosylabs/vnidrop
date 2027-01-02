using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Animation;

namespace VniDrop.Controls;

public static class Motion
{
    private static readonly Windows.UI.ViewManagement.UISettings Settings = new();
    private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<ProgressBar, Storyboard> Running = new();

    /// <summary>
    /// Eases a bar to its new value so byte counts that arrive in bursts read as
    /// steady progress. Jumps when Windows has animations turned off or the value
    /// goes back, such as a retried transfer.
    /// </summary>
    public static void AnimateProgress(ProgressBar bar, double value)
    {
        // Value is not a composition property, so the animation must opt in to
        // running on the UI thread; stop the last one so the two do not fight.
        if (Running.TryGetValue(bar, out var last))
        {
            last.Stop();
            Running.Remove(bar);
        }
        var from = bar.Value;
        if (!Settings.AnimationsEnabled || value <= from || bar.IsIndeterminate || bar.XamlRoot is null)
        {
            bar.Value = value;
            return;
        }
        var animation = new DoubleAnimation
        {
            From = from,
            To = value,
            Duration = TimeSpan.FromMilliseconds(350),
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            EnableDependentAnimation = true,
        };
        Storyboard.SetTarget(animation, bar);
        Storyboard.SetTargetProperty(animation, "Value");
        var storyboard = new Storyboard { Children = { animation } };
        storyboard.Completed += (_, _) =>
        {
            bar.Value = value;
            if (Running.TryGetValue(bar, out var current) && current == storyboard) Running.Remove(bar);
        };
        Running.AddOrUpdate(bar, storyboard);
        storyboard.Begin();
    }
}
