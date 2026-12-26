using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using SettingsViews = VniDrop.Views.Settings;

namespace VniDrop.Views;

public sealed partial class SettingsPage : Page
{
    private bool rendering;

    public SettingsPage()
    {
        InitializeComponent();
        Loaded += (_, _) => UpdateContentWidth();
        SizeChanged += (_, _) => UpdateContentWidth();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        var preferences = App.Window.Model.Preferences;
        PreferencesRow.Value = preferences.Username;
        ShowKeepRunning();
        AppearanceRow.Value = Strings.Get(preferences.Theme switch
        {
            "Light" => "appearance_light_mode",
            "Dark" => "appearance_dark_mode",
            _ => "appearance_system_mode",
        });
        NotificationsRow.Value = Strings.Get(preferences.Notifications ? "windows_on" : "windows_off");
        NotificationsRow.Description = Strings.Get(preferences.Notifications ? "notifications_description" : "notifications_request_prompt");
        NetworkRow.Value = Strings.Get(preferences.RelayMode switch
        {
            CoreRelayMode.Automatic => "relay_mode_automatic",
            CoreRelayMode.StrictCustom => "relay_mode_custom",
            CoreRelayMode.CustomWithDirectFallback => "relay_mode_custom_direct_fallback",
            CoreRelayMode.LocalOnly => "relay_mode_local_only",
            _ => throw new ArgumentOutOfRangeException(),
        });
        if (App.Window.Model.Snapshot is { } snapshot)
            DevicesRow.Description = string.Join(" · ", new[]
            {
                Strings.Plural("android_saved_count", (ulong)snapshot.Devices.Length),
                snapshot.BlockedDevices.Length > 0 ? Strings.Plural("blocked_devices_count", (ulong)snapshot.BlockedDevices.Length) : null,
            }.Where(part => part is not null));
        AboutRow.Description = Strings.Format("about_version_license", ("version", typeof(SettingsPage).Assembly.GetName().Version?.ToString(3) ?? Strings.Get("value_unavailable")), ("license", "Apache 2.0"));
    }

    private void ShowKeepRunning()
    {
        rendering = true;
        KeepRunning.IsOn = App.Window.Model.Preferences.KeepRunning;
        rendering = false;
    }

    private async void KeepRunningChanged(object sender, RoutedEventArgs e)
    {
        if (rendering) return;
        KeepRunning.IsEnabled = false;
        try
        {
            await App.Window.Model.SavePreferencesAsync(
                App.Window.Model.Preferences with { KeepRunning = KeepRunning.IsOn }, failureReportedByCaller: true);
        }
        catch (Exception ex)
        {
            App.Window.Model.Report(ex);
            ShowKeepRunning();
        }
        finally { KeepRunning.IsEnabled = true; }
    }

    private void OpenPreferences(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.PreferencesPage));
    private void OpenAppearance(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.AppearancePage));
    private void OpenNotifications(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.NotificationsPage));
    private void OpenStorage(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.StoragePage));
    private void OpenNetwork(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.NetworkPage));
    private void OpenBugReport(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.BugReportPage));
    private void OpenDevices(object sender, RoutedEventArgs e) => App.Window.ShowDevices();
    private void OpenAbout(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsViews.AboutPage));

    private void UpdateContentWidth()
    {
        var available = Math.Max(0, Root.ActualWidth - Root.Padding.Left - Root.Padding.Right);
        ContentColumn.Width = Math.Min(880, available);
    }
}
