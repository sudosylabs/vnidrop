namespace VniDrop.Core;

/// <summary>
/// The compact window's limits in physical pixels for a display scale. Windows applies size
/// limits in physical pixels, so they must be recomputed whenever the window reaches a display
/// with a different scale; limits from the launch display would clip or stretch the page.
/// </summary>
public readonly record struct CompactWindowSize(int Width, int MinHeight, int MaxHeight)
{
    public const int WidthEpx = 440;
    public const int MinHeightEpx = 520;
    public const int MaxHeightEpx = 880;
    public const int InitialHeightEpx = 600;

    public static CompactWindowSize For(double scale) => new(
        Px(WidthEpx, scale),
        Px(MinHeightEpx, scale),
        Px(MaxHeightEpx, scale));

    public static int InitialHeight(double scale) => Px(InitialHeightEpx, scale);

    /// <summary>
    /// The height to keep after moving from <paramref name="previousScale"/> to
    /// <paramref name="scale"/>: the same height in effective pixels, within the new limits.
    /// </summary>
    public static int HeightAfterScaleChange(int heightPx, double previousScale, double scale)
    {
        var limits = For(scale);
        return Math.Clamp((int)Math.Round(heightPx / previousScale * scale), limits.MinHeight, limits.MaxHeight);
    }

    private static int Px(int epx, double scale) => (int)Math.Round(epx * scale);
}

/// <summary>
/// The window's height at the scale it was last settled at. Windows resizes the window for a new
/// scale before the app follows, so its size by then is no longer the height the person had.
/// </summary>
public sealed class CompactWindowHeight(double scale, int height)
{
    private double scale = scale;
    private int height = height;

    public void Resized(int heightPx, double displayScale)
    {
        if (Same(displayScale)) height = heightPx;
    }

    /// <summary>The height to give the window at <paramref name="displayScale"/>, or null when the scale did not change.</summary>
    public int? MoveTo(double displayScale)
    {
        if (Same(displayScale)) return null;
        height = CompactWindowSize.HeightAfterScaleChange(height, scale, displayScale);
        scale = displayScale;
        return height;
    }

    private bool Same(double displayScale) => Math.Abs(displayScale - scale) < 0.001;
}
