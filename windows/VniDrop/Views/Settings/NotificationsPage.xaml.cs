using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Platform;

namespace VniDrop.Views.Settings;

public sealed partial class NotificationsPage : Page
{
    private bool initializing = true;
    private bool saving;

    public NotificationsPage()
    {
        InitializeComponent();
        Render();
        initializing = false;
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        initializing = true;
        Render();
        initializing = false;
    }

    private void Render()
    {
        var preferences = App.Window.Model.Preferences;
        Notifications.IsOn = preferences.Notifications;
        Notifications.IsEnabled = NativeNotifications.Available && !saving;
        NotificationUnavailable.IsOpen = !NativeNotifications.Available;
        SystemState.Text = NativeNotifications.Available ? Strings.Get("windows_allowed_in_settings") : "";
        SystemState.Visibility = NativeNotifications.Available ? Visibility.Visible : Visibility.Collapsed;
        RequestsTopic.IsChecked = preferences.NotificationTopics.Requests;
        DevicesTopic.IsChecked = preferences.NotificationTopics.Devices;
        FinishedTopic.IsChecked = preferences.NotificationTopics.Finished;
        RequestsTopic.IsEnabled = DevicesTopic.IsEnabled = FinishedTopic.IsEnabled = preferences.Notifications && !saving;
    }

    private async void TopicChanged(object sender, RoutedEventArgs e)
    {
        if (initializing || saving) return;
        var topics = new NotificationTopics(RequestsTopic.IsChecked == true, DevicesTopic.IsChecked == true, FinishedTopic.IsChecked == true);
        try { await App.Window.Model.SavePreferencesAsync(App.Window.Model.Preferences with { NotificationTopics = topics }); }
        catch (Exception ex)
        {
            App.Window.Model.Report(ex);
            App.Window.Model.DiscardPreferenceWriteFailure(PreferenceWriteScope.NotificationTopics);
            initializing = true;
            Render();
            initializing = false;
        }
    }

    private void Back(object sender, RoutedEventArgs e) => App.Window.GoBack();

    private async void NotificationsChanged(object sender, RoutedEventArgs e)
    {
        if (initializing || saving) return;
        saving = true;
        Notifications.IsEnabled = false;
        try { await App.Window.Model.SavePreferencesAsync(App.Window.Model.Preferences with { Notifications = Notifications.IsOn }); }
        catch (Exception ex)
        {
            App.Window.Model.Report(ex);
            initializing = true;
            Render();
            initializing = false;
            App.Window.Model.DiscardPreferenceWriteFailure(PreferenceWriteScope.Notifications);
        }
        finally
        {
            saving = false;
            initializing = true;
            Render();
            initializing = false;
        }
    }
}
