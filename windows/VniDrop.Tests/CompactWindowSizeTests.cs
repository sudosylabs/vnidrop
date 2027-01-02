using VniDrop.Core;
using Xunit;

namespace VniDrop.Tests;

public sealed class CompactWindowSizeTests
{
    [Fact]
    public void LimitsFollowTheDisplayScale()
    {
        Assert.Equal(new CompactWindowSize(440, 520, 880), CompactWindowSize.For(1.0));
        Assert.Equal(new CompactWindowSize(660, 780, 1320), CompactWindowSize.For(1.5));
    }

    [Fact]
    public void MovingToAHigherScaleKeepsTheSameEffectiveHeight()
    {
        // 700 epx at 100% is 1050 px at 150%, not 700 px (which would be 467 epx, below the minimum).
        Assert.Equal(1050, CompactWindowSize.HeightAfterScaleChange(700, 1.0, 1.5));
        Assert.Equal(700, CompactWindowSize.HeightAfterScaleChange(1050, 1.5, 1.0));
    }

    [Fact]
    public void AHeightOutsideTheNewLimitsIsClamped()
    {
        Assert.Equal(1320, CompactWindowSize.HeightAfterScaleChange(2000, 1.0, 1.5));
    }

    [Fact]
    public void AResizeWindowsMadeForTheNewScaleDoesNotReplaceTheHeightToKeep()
    {
        var window = new CompactWindowHeight(1.25, 750);

        // Windows has already resized the window, to a size held back by the old limits.
        window.Resized(1100, 1.75);
        Assert.Equal(1050, window.MoveTo(1.75));
        window.Resized(650, 1.25);
        Assert.Equal(750, window.MoveTo(1.25));
        Assert.Null(window.MoveTo(1.25));
    }

    [Fact]
    public void AHeightThePersonChoseIsKeptAcrossScales()
    {
        var window = new CompactWindowHeight(1.0, 600);
        window.Resized(700, 1.0);
        Assert.Equal(1050, window.MoveTo(1.5));
    }
}
