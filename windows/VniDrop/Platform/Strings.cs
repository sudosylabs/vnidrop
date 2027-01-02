using System.Globalization;
using Microsoft.Windows.ApplicationModel.Resources;
using VniDrop.Native;

namespace VniDrop.Platform;

public static class Strings
{
    private static readonly ResourceLoader Resources = new(Path.Combine(AppContext.BaseDirectory, "VniDrop.pri"), "Resources");
    private static readonly string[] SizeUnitKeys =
        ["windows_size_unit_byte", "windows_size_unit_kilobyte", "windows_size_unit_megabyte", "windows_size_unit_gigabyte", "windows_size_unit_terabyte"];
    public static string Get(string key)
    {
        try { var value = Resources.GetString(key); return string.IsNullOrEmpty(value) ? key : value; }
        catch (ArgumentException) { return key; }
    }
    public static string Format(string key, params (string Name, object? Value)[] arguments)
    {
        var text = Get(key);
        foreach (var (name, value) in arguments) text = text.Replace("{" + name + "}", Convert.ToString(value, CultureInfo.CurrentCulture));
        return text;
    }
    public static string Size(ulong bytes)
    {
        double size = bytes; var unit = 0;
        while (size >= 1024 && unit < SizeUnitKeys.Length - 1) { size /= 1024; unit++; }
        return $"{size.ToString(unit == 0 ? "N0" : "N1", CultureInfo.CurrentCulture)} {Get(SizeUnitKeys[unit])}";
    }
    public static string Plural(string key, ulong count) =>
        Format(key + "_" + Core.FileCountPlural.Category(count, CultureInfo.CurrentUICulture.Name), ("count", count));
    public static string FileSummary(ulong count, ulong bytes) => Plural("transfer_file_count", count) + " · " + Size(bytes);
    public static string Error(Exception error) => Get(error switch
    {
        VnidropException.DestinationExists => "error_destination_exists",
        VnidropException.StorageFull => "error_storage_full",
        VnidropException.FilesystemPermission or UnauthorizedAccessException => "error_filesystem",
        VnidropException.Filesystem or IOException => "error_selection_failed",
        VnidropException.Ticket or System.Text.DecoderFallbackException => "error_invalid_ticket",
        VnidropException.Network => "error_network",
        // Raised between saved devices in either direction, so none of these says "sender".
        VnidropException.DeviceUnavailable => "error_device_unavailable",
        VnidropException.OfferTimeout => "error_offer_timeout",
        VnidropException.RelayPolicyIncompatible => "error_relay_policy_incompatible",
        VnidropException.ProtocolIncompatible => "error_protocol_incompatible",
        VnidropException.Permission => "error_permission",
        VnidropException.Repository => "error_repository",
        VnidropException.SecureStorageMissing or VnidropException.SecureStorageCorrupted => "app_identity_reset_message",
        VnidropException.SecureStorageLocked or VnidropException.SecureStorageUnavailable => "app_secure_storage_unavailable_message",
        DllNotFoundException or BadImageFormatException => "error_missing_native_library",
        InvalidDataException or InvalidOperationException when error.Message.StartsWith("windows_") || error.Message == "error_invalid_ticket" => error.Message,
        _ => "windows_operation_failed",
    });
}
