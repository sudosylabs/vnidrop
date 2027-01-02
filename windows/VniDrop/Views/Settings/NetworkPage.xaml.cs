using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;

namespace VniDrop.Views.Settings;

public sealed partial class NetworkPage : Page
{
    private bool initializing = true;
    private bool saving;
    public NetworkPage()
    {
        InitializeComponent();
        LoadPreferences();
        initializing = false;
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        initializing = true;
        LoadPreferences();
        initializing = false;
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        if (!saving)
        {
            App.Window.Model.DiscardPreferenceWriteFailure(
                PreferenceWriteScope.RelayMode | PreferenceWriteScope.RelayUrls);
        }
        base.OnNavigatedFrom(e);
    }

    private void LoadPreferences()
    {
        var preferences = App.Window.Model.Preferences;
        ModeChoices.SelectedIndex = preferences.RelayMode switch
        {
            CoreRelayMode.Automatic => 0,
            CoreRelayMode.LocalOnly => 1,
            CoreRelayMode.CustomWithDirectFallback => 2,
            CoreRelayMode.StrictCustom => 3,
            _ => throw new ArgumentOutOfRangeException(nameof(preferences.RelayMode)),
        };
        RelayText.Text = string.Join("\r", preferences.RelayUrls);
        Render();
    }

    private CoreRelayMode SelectedMode() => ModeChoices.SelectedIndex switch
    {
        1 => CoreRelayMode.LocalOnly,
        2 => CoreRelayMode.CustomWithDirectFallback,
        3 => CoreRelayMode.StrictCustom,
        _ => CoreRelayMode.Automatic,
    };

    private string[] SelectedUrls() => RelayText.Text
        .Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries)
        .Select(url => url.Trim())
        .Where(url => url.Length > 0)
        .ToArray();

    private void ModeChanged(object sender, SelectionChangedEventArgs e)
    {
        if (RelayText is not null) Render();
    }

    private void UrlChanged(object sender, TextChangedEventArgs e)
    {
        if (!initializing) UpdateApplyState();
    }

    private void Render()
    {
        var custom = SelectedMode() is CoreRelayMode.StrictCustom or CoreRelayMode.CustomWithDirectFallback;
        RelayText.IsEnabled = custom && !saving;
        RelayHelp.Visibility = custom ? Visibility.Visible : Visibility.Collapsed;
        UpdateApplyState();
    }

    private void UpdateApplyState()
    {
        if (ApplyNetwork is null) return;
        var current = App.Window.Model.Preferences;
        var mode = SelectedMode();
        var valid = RelaySettingsPolicy.TryNormalize(mode, SelectedUrls(), current.RelayUrls, out var urls);
        ApplyNetwork.IsEnabled = !saving && (!valid || mode != current.RelayMode ||
            !urls.SequenceEqual(current.RelayUrls, StringComparer.Ordinal));
    }

    private void Back(object sender, RoutedEventArgs e) => App.Window.GoBack();

    private async void SaveNetwork(object sender, RoutedEventArgs e)
    {
        if (saving) return;
        var mode = SelectedMode();
        var current = App.Window.Model.Preferences;
        if (!RelaySettingsPolicy.TryNormalize(mode, SelectedUrls(), current.RelayUrls, out var urls))
        {
            App.Window.Model.Report(new InvalidDataException("windows_relay_invalid"));
            return;
        }

        saving = true;
        SetChoicesEnabled(false);
        RelayText.IsEnabled = false;
        CancelNetwork.IsEnabled = false;
        ApplyNetwork.Content = Strings.Get("relay_applying");
        UpdateApplyState();
        try
        {
            await App.Window.Model.SavePreferencesAsync(current with
            {
                RelayMode = mode,
                RelayUrls = urls,
            }, PreferenceWriteScope.RelayMode | PreferenceWriteScope.RelayUrls, failureReportedByCaller: true);
            saving = false;
            App.Window.GoBack();
            return;
        }
        catch (Exception ex) { App.Window.Model.Report(ex); }
        finally
        {
            saving = false;
            SetChoicesEnabled(true);
            CancelNetwork.IsEnabled = true;
            ApplyNetwork.Content = Strings.Get("relay_apply");
            Render();
        }
    }

    private void SetChoicesEnabled(bool enabled) => ModeChoices.IsEnabled = enabled;
}
