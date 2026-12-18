using System.Globalization;
using Microsoft.UI.Xaml;
using VniDrop.Core;
using VniDrop.Controls;
using VniDrop.Native;
using VniDrop.Platform;

namespace VniDrop.ViewModels;

public enum DevicePageAction
{
    None,
    AcceptPairing,
    DeclinePairing,
    RequestPairing,
    DeclineEligibility,
    Unblock,
}

public enum DeviceTransferAction
{
    None,
    Receive,
    Resume,
    Cancel,
    Delete,
}

public sealed record SavedDeviceItem
{
    public SavedDeviceItem(SavedDevice device, int transferCount, (int Interrupted, int AwaitingApproval) attention, bool isBusy)
    {
        Device = device;
        Name = SavedDevicesReadModel.DisplayName(device) ?? Strings.Get("saved_devices_unnamed");
        var status = new List<string>();
        if (attention.Interrupted > 0) status.Add(Strings.Plural("saved_devices_interrupted_count", (ulong)attention.Interrupted));
        if (attention.AwaitingApproval > 0) status.Add(Strings.Format("saved_devices_waiting_approval_count", ("count", attention.AwaitingApproval)));
        Detail = status.Count > 0 ? string.Join(" · ", status) : !string.IsNullOrWhiteSpace(device.localLabel)
            && !string.Equals(device.localLabel, device.remoteDisplayName, StringComparison.Ordinal)
                ? Strings.Format("saved_devices_authenticated_name", ("name", device.remoteDisplayName))
                : Strings.Format("saved_devices_endpoint", ("deviceId", device.endpointId));
        TransferCount = transferCount.ToString(CultureInfo.CurrentCulture);
        IsBusy = isBusy;
    }

    public SavedDevice Device { get; }

    public string Id => Device.endpointId;

    public string Name { get; }

    public string Detail { get; }

    public string TransferCount { get; }

    public bool IsBusy { get; }

    public bool IsEnabled => !IsBusy;

    public Visibility BusyVisibility => IsBusy ? Visibility.Visible : Visibility.Collapsed;

    public Visibility CountVisibility => TransferCount == "0" ? Visibility.Collapsed : Visibility.Visible;

    public string AutomationName => $"{Name}. {Detail}";
}

public sealed record DeviceActionRowItem
{
    private DeviceActionRowItem(
        string key,
        string endpointId,
        string name,
        string detail,
        string glyph,
        DevicePageAction primaryAction,
        string primaryText,
        DevicePageAction secondaryAction,
        string secondaryText,
        bool isBusy)
    {
        Key = key;
        EndpointId = endpointId;
        Name = name;
        Detail = detail;
        Glyph = glyph;
        PrimaryAction = primaryAction;
        PrimaryText = primaryText;
        SecondaryAction = secondaryAction;
        SecondaryText = secondaryText;
        IsBusy = isBusy;
    }

    public string Key { get; }

    public string EndpointId { get; }

    public string Name { get; }

    public string Detail { get; }

    public string Glyph { get; }

    public DevicePageAction PrimaryAction { get; }

    public string PrimaryText { get; }

    public DevicePageAction SecondaryAction { get; }

    public string SecondaryText { get; }

    public bool IsBusy { get; }

    public bool IsEnabled => !IsBusy;

    public Visibility BusyVisibility => IsBusy ? Visibility.Visible : Visibility.Collapsed;

    public Visibility PrimaryVisibility => PrimaryAction == DevicePageAction.None
        ? Visibility.Collapsed
        : Visibility.Visible;

    public Visibility SecondaryVisibility => SecondaryAction == DevicePageAction.None
        ? Visibility.Collapsed
        : Visibility.Visible;

    public string AutomationName => $"{Name}. {Detail}";

    public static DeviceActionRowItem Pending(DeviceRelationship relationship, string name, bool isBusy)
    {
        var incoming = relationship.state == DeviceRelationshipState.PendingIncoming;
        return new DeviceActionRowItem(
            $"relationship:{relationship.remoteEndpointId}",
            relationship.remoteEndpointId,
            name,
            incoming
                ? Strings.Get("saved_devices_pending_incoming")
                : Strings.Get("saved_devices_pending_outgoing"),
            "\uE8FA",
            incoming ? DevicePageAction.AcceptPairing : DevicePageAction.None,
            incoming ? Strings.Get("saved_devices_accept_pairing_action") : string.Empty,
            incoming ? DevicePageAction.DeclinePairing : DevicePageAction.None,
            incoming ? Strings.Get("saved_devices_decline_action") : string.Empty,
            isBusy);
    }

    public static DeviceActionRowItem Eligible(PairingEligibilitySummary eligible, string name, bool isBusy)
    {
        return new DeviceActionRowItem(
            $"eligibility:{eligible.peerEndpointId}",
            eligible.peerEndpointId,
            name,
            Strings.Get("saved_devices_eligibility_title"),
            "\uE8FB",
            DevicePageAction.RequestPairing,
            Strings.Get("saved_devices_remember_action"),
            DevicePageAction.DeclineEligibility,
            Strings.Get("saved_devices_decline_action"),
            isBusy);
    }

    private static string ShortId(string endpointId) =>
        endpointId.Length <= 12 ? endpointId : $"{endpointId[..4]}…{endpointId[^4..]}";

    public static DeviceActionRowItem Blocked(string endpointId, bool isBusy)
    {
        return new DeviceActionRowItem(
            $"blocked:{endpointId}",
            endpointId,
            Strings.Get("saved_devices_unknown"),
            Strings.Format("device_id_short", ("deviceId", ShortId(endpointId))),
            "\uE733",
            DevicePageAction.Unblock,
            Strings.Get("windows_unblock"),
            DevicePageAction.None,
            string.Empty,
            isBusy);
    }
}

public sealed class DeviceTransferItem
{
    private readonly bool showsProgress;

    public DeviceTransferItem(
        TargetedTransfer transfer,
        string peerName,
        bool mutationBusy,
        bool receiveRunning,
        ulong? sendingBytes = null)
    {
        Transfer = transfer;
        PeerName = peerName;
        var fact = SavedDevicesReadModel.TransferItem(transfer, peerName);
        var availability = fact.EvaluateAvailability(receiveRunning, mutationBusy);
        IsBusy = availability.ShowBusy;
        IsPrimaryEnabled = availability.CanStart;
        IsSecondaryEnabled = fact.AvailableActions.Contains(SavedDeviceTransferAction.Delete)
            ? availability.CanDelete
            : availability.CanCancel;
        IsMoreEnabled = availability.CanOpenActions;
        showsProgress = fact.ProgressFraction is not null;

        var incoming = fact.Direction == SavedDeviceTransferDirection.Incoming;
        Direction = Strings.Format(
            incoming ? "saved_devices_transfer_direction_incoming" : "saved_devices_transfer_direction_outgoing",
            ("device", peerName));
        Summary = $"{Strings.Format("saved_devices_transfer_files", ("count", transfer.fileCount), ("size", Strings.Size(transfer.totalSize)))} · {Direction}";
        // Outgoing and connecting or transferring: Sending while the provider serves a request.
        Status = !incoming && sendingBytes is { } bytes
            && transfer.state is TargetedTransferState.Connecting or TargetedTransferState.Transferring
            ? Strings.Format("format_separated_pair", ("first", Strings.Get("progress_sending")), ("second", Strings.Size(bytes)))
            : Strings.Get(StatusKey(transfer.state));
        StatusTone = Tone(transfer.state);
        StatusGlyph = Glyph(transfer.state, incoming);
        Progress = fact.ProgressFraction is { } fraction
            ? Math.Clamp(fraction * 100d, 0d, 100d)
            : 0d;
        ProgressText = Strings.Format(
            "saved_devices_transfer_progress",
            ("verified", Strings.Size(transfer.verifiedBytes)),
            ("total", Strings.Size(transfer.totalSize)));

        if (fact.AvailableActions.Contains(SavedDeviceTransferAction.Receive))
        {
            PrimaryAction = DeviceTransferAction.Receive;
            PrimaryText = Strings.Get("saved_devices_transfer_receive");
        }
        else if (fact.AvailableActions.Contains(SavedDeviceTransferAction.Resume))
        {
            PrimaryAction = DeviceTransferAction.Resume;
            PrimaryText = Strings.Get("saved_devices_transfer_resume");
        }

        SecondaryAction = fact.AvailableActions.Contains(SavedDeviceTransferAction.Delete)
            ? DeviceTransferAction.Delete
            : DeviceTransferAction.Cancel;
        SecondaryText = Strings.Get(SecondaryAction == DeviceTransferAction.Delete
            ? "saved_devices_transfer_delete"
            : "saved_devices_transfer_cancel");
    }

    public TargetedTransfer Transfer { get; }

    public string Id => Transfer.id;

    public string PeerId => SavedDevicesReadModel.PeerEndpointId(Transfer);

    public string PeerName { get; }

    public string Title => Transfer.transferName;

    public string Direction { get; }

    public string Summary { get; }

    public string Status { get; }

    public StatusTone StatusTone { get; }

    public string StatusGlyph { get; }

    public double Progress { get; }

    public string ProgressText { get; }

    public DeviceTransferAction PrimaryAction { get; } = DeviceTransferAction.None;

    public string PrimaryText { get; } = string.Empty;

    public DeviceTransferAction SecondaryAction { get; }

    public string SecondaryText { get; }

    public bool IsBusy { get; }

    public bool IsPrimaryEnabled { get; }

    public bool IsSecondaryEnabled { get; }

    public bool IsMoreEnabled { get; }

    public Visibility BusyVisibility => IsBusy ? Visibility.Visible : Visibility.Collapsed;

    public Visibility PrimaryVisibility => PrimaryAction == DeviceTransferAction.None
        ? Visibility.Collapsed
        : Visibility.Visible;

    public Visibility ProgressVisibility => showsProgress ? Visibility.Visible : Visibility.Collapsed;

    public string AutomationName => $"{Title}. {Summary}. {Status}";

    private static string StatusKey(TargetedTransferState state)
    {
        return state switch
        {
            TargetedTransferState.Preparing => "status_preparing",
            TargetedTransferState.Offering => "status_offering",
            TargetedTransferState.AwaitingApproval => "status_awaiting_approval",
            TargetedTransferState.Approved => "status_approved",
            TargetedTransferState.Connecting => "status_connecting",
            TargetedTransferState.Transferring => "status_transferring",
            TargetedTransferState.Interrupted => "status_interrupted",
            TargetedTransferState.Completed => "status_completed",
            TargetedTransferState.Declined => "status_declined",
            TargetedTransferState.Cancelled or TargetedTransferState.Deleted => "status_cancelled",
            TargetedTransferState.Failed => "status_failed",
            _ => throw new ArgumentOutOfRangeException(nameof(state), state, null),
        };
    }

    private static StatusTone Tone(TargetedTransferState state)
    {
        return state switch
        {
            TargetedTransferState.Completed => StatusTone.Success,
            TargetedTransferState.Failed => StatusTone.Critical,
            TargetedTransferState.Interrupted or TargetedTransferState.AwaitingApproval => StatusTone.Warning,
            TargetedTransferState.Offering
                or TargetedTransferState.Approved
                or TargetedTransferState.Connecting
                or TargetedTransferState.Transferring => StatusTone.Accent,
            _ => StatusTone.Neutral,
        };
    }

    private static string Glyph(TargetedTransferState state, bool incoming)
    {
        return state switch
        {
            TargetedTransferState.Preparing or TargetedTransferState.AwaitingApproval => "\uE823",
            TargetedTransferState.Offering => "\uE724",
            TargetedTransferState.Approved or TargetedTransferState.Completed => "\uE73E",
            TargetedTransferState.Connecting => "\uE968",
            TargetedTransferState.Transferring => incoming ? "\uE896" : "\uE898",
            TargetedTransferState.Interrupted => "\uE7BA",
            TargetedTransferState.Failed => "\uEA39",
            TargetedTransferState.Declined or TargetedTransferState.Cancelled or TargetedTransferState.Deleted => "\uE711",
            _ => throw new ArgumentOutOfRangeException(nameof(state), state, null),
        };
    }
}

/// The glyph, platform name and last-seen day shown for a saved device.
public static class DeviceLabels
{
    public static string Glyph(DevicePlatform platform) => platform switch
    {
        DevicePlatform.Android or DevicePlatform.Ios => "",
        DevicePlatform.Macos or DevicePlatform.Linux => "",
        DevicePlatform.Windows => "",
        DevicePlatform.Unknown => "\uE703",
        _ => throw new ArgumentOutOfRangeException(nameof(platform)),
    };

    public static string? PlatformName(DevicePlatform platform) => platform switch
    {
        DevicePlatform.Android => "Android",
        DevicePlatform.Ios => "iOS",
        DevicePlatform.Macos => "macOS",
        DevicePlatform.Linux => "Linux",
        DevicePlatform.Windows => "Windows",
        DevicePlatform.Unknown => null,
        _ => throw new ArgumentOutOfRangeException(nameof(platform)),
    };

    public static string? LastSeen(long? milliseconds)
    {
        if (milliseconds is not { } value) return null;
        var seen = DateTimeOffset.FromUnixTimeMilliseconds(value).LocalDateTime;
        var day = HomeDevices.Day(seen, DateTime.Now) switch
        {
            LastSeenDay.Today => Strings.Get("linux_today"),
            LastSeenDay.Yesterday => Strings.Get("linux_yesterday"),
            LastSeenDay.Earlier => seen.ToString(seen.Year == DateTime.Now.Year ? "d MMM" : "d MMM yyyy"),
            _ => throw new ArgumentOutOfRangeException(nameof(milliseconds)),
        };
        return Strings.Format("saved_devices_last_seen", ("time", day));
    }

    /// “Android · Last seen today”, or whichever part is known.
    public static string Status(SavedDevice device)
    {
        var parts = new[] { PlatformName(device.remotePlatform), LastSeen(device.lastAuthenticatedAt) }.Where(part => part is not null).ToArray();
        return parts.Length == 2
            ? Strings.Format("format_separated_pair", ("first", parts[0]), ("second", parts[1]))
            : parts.FirstOrDefault() ?? "";
    }
}
