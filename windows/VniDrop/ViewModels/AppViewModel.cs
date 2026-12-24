using System.Collections.ObjectModel;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;

namespace VniDrop.ViewModels;

public sealed class AppViewModel : ObservableModel
{
    private readonly RuntimeProfile runtime;
    private readonly SemaphoreSlim preferenceSave = new(1, 1);
    private readonly PreferenceWriteAdmission preferenceWriteAdmission = new();
    private readonly PreferenceWriteTracker preferenceWrites = new();
    private readonly MaintenanceGate maintenance = new();
    private readonly object targetedReceiveGate = new();
    private readonly Dictionary<string, Task> targetedReceives = [];
    public CoreSession Session => runtime.Session;
    public FilePreviewStore Previews { get; }
    public event Action<ulong>? PreviewSaved;
    private HashSet<ulong>? previewIds;
    public AppPreferences Preferences => runtime.Preferences;
    private bool maintaining;
    public bool Maintaining { get => maintaining; private set => Set(ref maintaining, value); }
    public CoreSnapshot? Snapshot { get; private set; }
    public ObservableCollection<TransferItem> Outgoing { get; } = [];
    public ObservableCollection<TransferItem> Incoming { get; } = [];
    public ObservableCollection<TransferItem> Transfers { get; } = [];
    private readonly TransferEventHistory transferEvents = new();
    public event Action? Updated;
    public event Action? TargetedReceiveChanged;
    private bool ready;
    public bool Ready { get => ready; private set => Set(ref ready, value); }
    private bool starting;
    public bool Starting { get => starting; private set => Set(ref starting, value); }
    private string error = "";
    public string Error { get => error; private set { Set(ref error, value); Changed(nameof(HasError)); } }
    public bool HasError => Error.Length > 0;
    public bool CanResetIdentity { get; private set; }
    public bool HasRequests => Snapshot is { } snapshot && PairingPromptPolicy.HasPending(
        snapshot.Requests,
        snapshot.Offers,
        snapshot.Relationships,
        snapshot.RememberableDevices);
    private int activeTransfers;
    public int ActiveTransfers
    {
        get => activeTransfers;
        private set
        {
            if (!Set(ref activeTransfers, value)) return;
            Changed(nameof(HasActiveTransfers)); Changed(nameof(ActiveTransfersText));
        }
    }
    public bool HasActiveTransfers => ActiveTransfers > 0;
    public string ActiveTransfersText => Strings.Plural("transfers_active_count", (ulong)ActiveTransfers);
    private long lastRevision = -1;
    private readonly RefreshGate refreshGate = new();

    public AppViewModel(string profile)
    {
        runtime = new(profile);
        Previews = new(profile);
    }

    public async Task SavePreviewAsync(ulong transferId, IReadOnlyList<DraftSource> sources)
    {
        try
        {
            foreach (var source in sources)
            {
                if (await WindowsFilePreviews.ReadAsync(source.Path) is not { } bytes) continue;
                if (!Outgoing.Any(item => item.Transfer.transferId == transferId)) return;
                await Task.Run(() => Previews.Save(transferId, bytes));
                PreviewSaved?.Invoke(transferId);
                break;
            }
        }
        // A missing thumbnail must not turn a successful share into a retry.
        catch (Exception) { }
    }
    /// <summary>The saved settings a failed start used; the error page can change their network part.</summary>
    public AppPreferences? StartupPreferences { get; private set; }

    /// <summary>
    /// Startup failed while the saved mode allows only the person's own relays. Retry cannot help
    /// while they are down, so the error page says so and offers the network settings.
    /// </summary>
    public bool NeedsNetworkSettings { get; private set; }

    public async Task StartAsync(bool resetIdentity = false)
    {
        if (Starting || Ready) return;
        Starting = true; ClearError();
        AppPreferences? preferences = null;
        try
        {
            preferences = AppPreferences.Load(Session.ProfileDirectory);
            if (!File.Exists(Path.Combine(Session.ProfileDirectory, "windows-preferences.json")) && !File.Exists(Path.Combine(Session.ProfileDirectory, "app_preferences.preferences_pb")))
                preferences = preferences with { ReceiveDirectory = WindowsFiles.DownloadsDirectory() };
            await runtime.InitializeAsync(preferences, resetIdentity);
            CanResetIdentity = false;
            SetNeedsNetworkSettings(false);
            Ready = true;
            await RefreshAsync(true);
        }
        catch (Exception ex)
        {
            CanResetIdentity = ex is VnidropException.SecureStorageMissing or VnidropException.SecureStorageCorrupted;
            StartupPreferences = preferences;
            var storage = ex is VnidropException.SecureStorageMissing or VnidropException.SecureStorageCorrupted
                or VnidropException.SecureStorageUnavailable or VnidropException.SecureStorageLocked;
            SetNeedsNetworkSettings(!storage && preferences?.RelayMode == CoreRelayMode.StrictCustom);
            // Strict mode can explain the failure but does not prove it: keep the real error first.
            if (NeedsNetworkSettings) Error = $"{Strings.Error(ex)} {Strings.Get("startup_strict_relay_body")}";
            else Report(ex);
            Changed(nameof(CanResetIdentity));
        }
        finally { Starting = false; }
    }

    /// <summary>Starts the core with network settings chosen on the startup error page.</summary>
    public async Task StartWithNetworkAsync(CoreRelayMode mode, IReadOnlyList<string> relayUrls)
    {
        if (Starting || Ready || StartupPreferences is not { } saved) return;
        Starting = true; ClearError();
        try
        {
            await runtime.StartWithNetworkAsync(saved with { RelayMode = mode, RelayUrls = [.. relayUrls] });
            SetNeedsNetworkSettings(false);
            Ready = true;
            await RefreshAsync(true);
        }
        catch (Exception ex)
        {
            if (mode == CoreRelayMode.StrictCustom) Error = $"{Strings.Error(ex)} {Strings.Get("startup_strict_relay_body")}";
            else Report(ex);
        }
        finally { Starting = false; }
    }

    private void SetNeedsNetworkSettings(bool value)
    {
        if (NeedsNetworkSettings == value) return;
        NeedsNetworkSettings = value;
        Changed(nameof(NeedsNetworkSettings));
    }

    public async Task RefreshAsync(bool force = false)
    {
        if (!Ready || (!force && lastRevision == Session.Revision)) return;
        await refreshGate.RunAsync(force, async () =>
        {
            if (!Ready || (!force && lastRevision == Session.Revision)) return;
            var session = Session;
            var revision = session.Revision;
            try
            {
                var snapshot = await session.SnapshotAsync(force);
                // Live provider requests change with every progress event, so they are read on each refresh.
                var senderProgress = await session.RunAsync(c => c.ListSenderProgress());
                var artifacts = !ReferenceEquals(snapshot, Snapshot) && snapshot.Transfers.Any(t => t.Direction == InvitationDirection.Receive && t.Status == InvitationStatus.Done
                    && !Incoming.Any(item => item.Transfer.localId == t.Value.localId && item.PreviewPath.Length > 0))
                    ? await session.RunAsync(c => c.ListReceivedArtifacts()) : null;
                if (!Ready || !ReferenceEquals(session, Session)) return;
                if (lastRevision < 0)
                {
                    var history = await session.RunAsync(c => c.ListEvents(null));
                    if (!Ready || !ReferenceEquals(session, Session)) return;
                    transferEvents.AddRange(history);
                }
                transferEvents.AddRange(session.DrainEvents());
                if (Snapshot is { } previous)
                {
                    var currentIds = snapshot.Transfers.Select(transfer => transfer.Value.transferId).ToHashSet();
                    foreach (var previousTransfer in previous.Transfers)
                        if (!currentIds.Contains(previousTransfer.Value.transferId))
                            transferEvents.Remove(previousTransfer.Value.transferId);
                }
                Snapshot = snapshot;
                SenderProgress = senderProgress;
                Sync(Outgoing, snapshot.Transfers.Where(t => t.Direction == InvitationDirection.Send));
                Sync(Incoming, snapshot.Transfers.Where(t => t.Direction == InvitationDirection.Receive));
                Sync(Transfers, snapshot.Transfers.Where(t => t.Direction is InvitationDirection.Send or InvitationDirection.Receive));
                if (artifacts is not null)
                {
                    foreach (var item in Incoming)
                        item.PreviewPath = artifacts.FirstOrDefault(a => a.transferLocalId == item.Transfer.localId)?.locator ?? "";
                }
                var activePreviewIds = Outgoing.Select(item => item.Transfer.transferId).ToHashSet();
                if (previewIds is null || !previewIds.SetEquals(activePreviewIds))
                {
                    previewIds = activePreviewIds;
                    try { await Task.Run(() => Previews.Retain(activePreviewIds)); }
                    catch (Exception) { }
                }
                if (!Ready || !ReferenceEquals(session, Session)) return;
                lastRevision = revision;
                ActiveTransfers = TransferPresentation.ActiveCount(snapshot.Transfers, snapshot.TargetedTransfers);
                Changed(nameof(Snapshot)); Changed(nameof(HasRequests)); Updated?.Invoke();
            }
            catch (Exception ex) { Report(ex); }
        });
    }

    private void Sync(ObservableCollection<TransferItem> destination, IEnumerable<InvitationTransfer> transfers)
    {
        var rows = transfers.OrderByDescending(t => t.Value.createdAt).ToArray();
        var ids = rows.Select(t => t.Value.localId).ToHashSet();
        foreach (var obsolete in destination.Where(t => !ids.Contains(t.Transfer.localId)).ToArray()) destination.Remove(obsolete);
        for (var i = 0; i < rows.Length; i++)
        {
            var row = destination.FirstOrDefault(t => t.Transfer.localId == rows[i].Value.localId);
            if (row is null) { row = new(rows[i]); destination.Insert(i, row); }
            else if (destination.IndexOf(row) != i) destination.Move(destination.IndexOf(row), i);
            row.Update(rows[i], EventsForTransfer(rows[i].Value.transferId, includeEndpointEvents: rows[i].Direction == InvitationDirection.Send), Snapshot?.Requests ?? [], SenderProgress);
        }
    }

    /// <summary>The provider's live requests; activity for receivers, never their share of a transfer.</summary>
    public SenderProgress[] SenderProgress { get; private set; } = [];

    public IReadOnlyList<RunningReceive> RunningReceives() => Snapshot is { } snapshot
        ? TransferActivity.Receives(snapshot, transfer => TransferPresentation.Progress(
            EventsForTransfer(transfer.transferId), transfer.transferId, transfer.direction, transfer.totalSize))
        : [];

    public CoreEvent[] EventsForTransfer(ulong transferId, bool includeEndpointEvents = false) =>
        transferEvents.ForTransfer(transferId, includeEndpointEvents);

    public async Task<CoreEvent[]> ActivityEventsAsync(ulong transferId)
    {
        var session = Session;
        try
        {
            var persisted = await session.RunAsync(core => core.ListEvents(transferId));
            if (!ReferenceEquals(session, Session)) return [];
            return TransferEventHistory.InOrder(persisted.Concat(EventsForTransfer(transferId)));
        }
        catch (Exception ex)
        {
            Report(ex);
            return ReferenceEquals(session, Session) ? EventsForTransfer(transferId) : [];
        }
    }

    public async Task<bool> PerformAsync(Func<Task> action)
    {
        try { await action(); await RefreshAsync(true); return true; }
        catch (Exception ex) { Report(ex); return false; }
    }

    public bool IsTargetedReceiveRunning(string transferId)
    {
        lock (targetedReceiveGate) return targetedReceives.ContainsKey(transferId);
    }

    public bool StartTargetedReceive(string transferId, bool resume)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(transferId);
        var activation = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var operation = RunTargetedReceiveAsync(
            transferId,
            resume,
            Preferences.ReceiveDirectory,
            activation.Task);
        lock (targetedReceiveGate)
        {
            if (targetedReceives.ContainsKey(transferId))
            {
                activation.SetResult(false);
                return false;
            }
            targetedReceives.Add(transferId, operation);
        }

        TargetedReceiveChanged?.Invoke();
        activation.SetResult(true);
        return true;
    }

    private async Task RunTargetedReceiveAsync(
        string transferId,
        bool resume,
        string destination,
        Task<bool> activation)
    {
        if (!await activation)
        {
            return;
        }

        try
        {
            await PerformAsync(() => Session.RunAsync(core =>
            {
                if (resume)
                {
                    core.ResumeTargetedTransfer(transferId, destination);
                }
                else
                {
                    core.ReceiveTargetedTransfer(transferId, destination);
                }
            }));
        }
        finally
        {
            lock (targetedReceiveGate) targetedReceives.Remove(transferId);
            TargetedReceiveChanged?.Invoke();
        }
    }

    public void Report(Exception ex) => Error = Strings.Error(ex);
    public void Report(string messageKey) => Error = Strings.Get(messageKey);
    public void ClearError() => Error = "";

    public async Task ClearCacheAsync()
    {
        await MaintainAsync(runtime.ClearCacheAsync);
    }

    public Task SavePreferencesAsync(
        AppPreferences preferences,
        PreferenceWriteScope explicitScope = PreferenceWriteScope.None,
        CancellationToken abandonmentToken = default,
        bool failureReportedByCaller = false) =>
        preferenceWriteAdmission.Start(() => SavePreferencesAdmitted(
            preferences,
            explicitScope,
            abandonmentToken,
            failureReportedByCaller));

    private Task SavePreferencesAdmitted(
        AppPreferences preferences,
        PreferenceWriteScope explicitScope,
        CancellationToken abandonmentToken,
        bool failureReportedByCaller)
    {
        if (abandonmentToken.IsCancellationRequested)
            return Task.CompletedTask;
        var current = Preferences;
        var changedScope = ChangedPreferenceScope(current, preferences);
        var mustFollowPendingWrite = explicitScope != PreferenceWriteScope.None
            && preferenceWrites.HasPending(explicitScope);
        if (changedScope == PreferenceWriteScope.None && !mustFollowPendingWrite)
        {
            if (!abandonmentToken.IsCancellationRequested)
                preferenceWrites.Resolve(explicitScope);
            return Task.CompletedTask;
        }
        var scope = explicitScope | changedScope;
        var operation = SavePreferencesCoreAsync(preferences, scope);
        return preferenceWrites.Track(operation, scope, abandonmentToken, failureReportedByCaller);
    }

    public Task FlushPreferenceWritesAsync() => preferenceWrites.FlushAsync();
    public void PausePreferenceWrites() => preferenceWriteAdmission.Pause();
    public void ResumePreferenceWrites() => preferenceWriteAdmission.Resume();
    public void DiscardPreferenceWriteFailure(PreferenceWriteScope scope) => preferenceWrites.Resolve(scope);

    public async Task WaitForMaintenanceAsync()
    {
        try { await maintenance.WaitAsync(); }
        catch { }
    }

    private async Task SavePreferencesCoreAsync(AppPreferences requested, PreferenceWriteScope scope)
    {
        await preferenceSave.WaitAsync();
        try
        {
            var current = Preferences;
            var preferences = current with
            {
                Username = HasScope(scope, PreferenceWriteScope.Username) ? requested.Username : current.Username,
                ReceiveDirectory = HasScope(scope, PreferenceWriteScope.ReceiveDirectory) ? requested.ReceiveDirectory : current.ReceiveDirectory,
                Theme = HasScope(scope, PreferenceWriteScope.Theme) ? requested.Theme : current.Theme,
                Notifications = HasScope(scope, PreferenceWriteScope.Notifications) ? requested.Notifications : current.Notifications,
                NotificationTopics = HasScope(scope, PreferenceWriteScope.NotificationTopics) ? requested.NotificationTopics : current.NotificationTopics,
                KeepRunning = HasScope(scope, PreferenceWriteScope.KeepRunning) ? requested.KeepRunning : current.KeepRunning,
                RelayMode = HasScope(scope, PreferenceWriteScope.RelayMode) ? requested.RelayMode : current.RelayMode,
                RelayUrls = HasScope(scope, PreferenceWriteScope.RelayUrls) ? requested.RelayUrls : current.RelayUrls,
                DiagnosticsInstallId = HasScope(scope, PreferenceWriteScope.DiagnosticsInstallId)
                    ? requested.DiagnosticsInstallId : current.DiagnosticsInstallId,
            };
            var networkChanged = current.RelayMode != preferences.RelayMode
                || !current.RelayUrls.SequenceEqual(preferences.RelayUrls);
            if (networkChanged) await MaintainAsync(() => runtime.SavePreferencesAsync(preferences));
            else await runtime.SavePreferencesAsync(preferences);
            Changed(nameof(Preferences));
        }
        finally { preferenceSave.Release(); }
    }

    private static PreferenceWriteScope ChangedPreferenceScope(AppPreferences current, AppPreferences requested)
    {
        var scope = PreferenceWriteScope.None;
        if (current.Username != requested.Username) scope |= PreferenceWriteScope.Username;
        if (current.ReceiveDirectory != requested.ReceiveDirectory) scope |= PreferenceWriteScope.ReceiveDirectory;
        if (current.Theme != requested.Theme) scope |= PreferenceWriteScope.Theme;
        if (current.Notifications != requested.Notifications) scope |= PreferenceWriteScope.Notifications;
        if (current.NotificationTopics != requested.NotificationTopics) scope |= PreferenceWriteScope.NotificationTopics;
        if (current.KeepRunning != requested.KeepRunning) scope |= PreferenceWriteScope.KeepRunning;
        if (current.RelayMode != requested.RelayMode) scope |= PreferenceWriteScope.RelayMode;
        if (!current.RelayUrls.SequenceEqual(requested.RelayUrls)) scope |= PreferenceWriteScope.RelayUrls;
        if (current.DiagnosticsInstallId != requested.DiagnosticsInstallId) scope |= PreferenceWriteScope.DiagnosticsInstallId;
        return scope;
    }

    private static bool HasScope(PreferenceWriteScope scope, PreferenceWriteScope field) => (scope & field) == field;

    private Task MaintainAsync(Func<Task> operation) => maintenance.RunAsync(() => MaintainCoreAsync(operation));

    private async Task MaintainCoreAsync(Func<Task> operation)
    {
        Maintaining = true; Ready = false;
        var previous = Session;
        try { await operation(); }
        finally
        {
            Ready = Session.IsAvailable; lastRevision = -1;
            if (!ReferenceEquals(previous, Session)) transferEvents.Clear();
            try { await RefreshAsync(true); }
            finally { Maintaining = false; }
        }
    }
}
