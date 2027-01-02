using VniDrop.Core;
using VniDrop.Native;
using Xunit;

namespace VniDrop.Tests;

public class HomeDevicesTests
{
    [Fact]
    public void HomeShowsTheThreeMostRecentlySeenDevices()
    {
        SavedDevice Device(string id, long created, long? seen) =>
            new(id, null, id, DevicePlatform.Android, DeviceFormFactor.Unknown, created, seen);
        var devices = new[]
        {
            Device("never-seen-old", 1, null),
            Device("seen-late", 2, 900),
            Device("never-seen-new", 800, null),
            Device("seen-early", 3, 100),
            Device("seen-middle", 4, 500),
        };

        Assert.Equal(
            ["seen-late", "never-seen-new", "seen-middle"],
            HomeDevices.Recent(devices).Select(device => device.endpointId));
    }

    [Theory]
    [InlineData("2026-12-13T08:00", LastSeenDay.Today)]
    [InlineData("2026-12-12T23:59", LastSeenDay.Yesterday)]
    [InlineData("2026-12-11T12:00", LastSeenDay.Earlier)]
    public void LastSeenUsesCalendarDays(string seen, LastSeenDay expected) =>
        Assert.Equal(expected, HomeDevices.Day(DateTime.Parse(seen), new DateTime(2026, 12, 13, 0, 30, 0)));
}
