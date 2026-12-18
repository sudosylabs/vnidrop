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
}
