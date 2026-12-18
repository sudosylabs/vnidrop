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
