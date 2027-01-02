using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using Microsoft.Win32;
using VniDrop.Platform;

namespace VniDrop.Views.Settings;

public sealed partial class AboutPage : Page
{
    public AboutPage() => InitializeComponent();

    private const string License = "Apache 2.0";

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        var version = typeof(AboutPage).Assembly.GetName().Version?.ToString(3) ?? Strings.Get("value_unavailable");
        VersionText.Text = Strings.Format("about_version_license", ("version", version), ("license", License));
        LicenseValue.Text = License;
        SystemText.Text = Strings.Format("format_separated_pair", ("first", Environment.OSVersion.VersionString), ("second", DeviceModel()));
    }

    private void Back(object sender, RoutedEventArgs e) => App.Window.GoBack();

    private async void LicenseRowClick(object sender, RoutedEventArgs e) =>
        await Windows.System.Launcher.LaunchUriAsync(new Uri("https://www.apache.org/licenses/LICENSE-2.0"));

    private async void PrivacyRowClick(object sender, RoutedEventArgs e) =>
        await Windows.System.Launcher.LaunchUriAsync(new Uri("https://vnidrop.sudosy.fr/privacy/"));

    private void ReportRowClick(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(BugReportPage));

    private static string DeviceModel()
    {
        try
        {
            const string bios = @"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\BIOS";
            var manufacturer = Registry.GetValue(bios, "SystemManufacturer", null) as string;
            var product = Registry.GetValue(bios, "SystemProductName", null) as string;
            var value = string.Join(" ", new[] { manufacturer, product }
                .Where(part => !string.IsNullOrWhiteSpace(part))
                .Distinct(StringComparer.OrdinalIgnoreCase));
            return string.IsNullOrWhiteSpace(value) ? Environment.MachineName : value;
        }
        catch
        {
            return Environment.MachineName;
        }
    }
}
