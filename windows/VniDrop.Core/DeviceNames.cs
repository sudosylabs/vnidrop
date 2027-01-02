using VniDrop.Native;

namespace VniDrop.Core;

public static class DeviceNames
{
    public static string For(CoreSnapshot snapshot, string endpointId, string? requestName = null)
    {
        if (snapshot.Devices.FirstOrDefault(device => device.endpointId == endpointId) is { } saved)
        {
            if (!string.IsNullOrWhiteSpace(saved.localLabel))
            {
                return saved.localLabel!;
            }
            if (!string.IsNullOrWhiteSpace(saved.remoteDisplayName))
            {
                return saved.remoteDisplayName;
            }
        }

        var eligibleName = snapshot.EligibleDevices
            .FirstOrDefault(candidate => candidate.peerEndpointId == endpointId)
            ?.remoteDisplayName;
        if (!string.IsNullOrWhiteSpace(eligibleName))
        {
            return eligibleName;
        }
        return string.IsNullOrWhiteSpace(requestName) ? endpointId : requestName;
    }
}
