using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Native;

namespace VniDrop.Views;

public sealed partial class DeviceDetailsPage : Page
{
    private string? endpointId;
    private bool subscribed;

    public DeviceDetailsPage()
    {
        InitializeComponent();
        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
        Details.DeviceUnavailable += DeviceUnavailable;
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        endpointId = e.Parameter as string;
        Update();
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (!subscribed)
        {
            App.Window.Model.Updated += ModelUpdated;
            subscribed = true;
        }
        Update();
    }

    private void OnUnloaded(object sender, RoutedEventArgs e)
    {
        if (subscribed)
        {
            App.Window.Model.Updated -= ModelUpdated;
            subscribed = false;
        }
    }

    private void ModelUpdated()
    {
        if (!DispatcherQueue.HasThreadAccess)
        {
            DispatcherQueue.TryEnqueue(Update);
            return;
        }
        Update();
    }

    private void Update()
    {
        if (string.IsNullOrWhiteSpace(endpointId))
        {
            return;
        }

        Details.ShowDevice(endpointId);
        SendButton.IsEnabled = Details.CanSend;
    }

    private void Back(object sender, RoutedEventArgs e)
    {
        if (!App.Window.GoBack()) App.Window.ShowHome();
    }

    private async void SendFiles(object sender, RoutedEventArgs e) => await Details.SendFilesAsync();

    private void DeviceUnavailable(object? sender, EventArgs e) => App.Window.GoBack();
}
