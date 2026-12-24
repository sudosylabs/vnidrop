using System.Text;
using VniDrop.Core;
using VniDrop.Native;
using Xunit;

namespace VniDrop.Tests;

public class PresentationTests
{
    [Fact]
    public void InvitationAndReceiverCompletionDecodeTheirOwnWireValues()
    {
        Assert.Equal(InvitationStatus.Done, InvitationStatusCodec.Parse("done"));
        Assert.Equal(InvitationStatus.Unknown, InvitationStatusCodec.Parse("completed"));
        Assert.Equal(ReceiverStatus.Completed, InvitationStatusCodec.ParseReceiver("completed"));
        Assert.Equal(ReceiverStatus.Unknown, InvitationStatusCodec.ParseReceiver("done"));
    }

    [Fact]
    public void TransferProjectionPreservesUnknownDirectionAndLifecycle()
    {
        var raw = Stored(42, "completed") with { direction = "unknown-direction" };
        var transfer = new InvitationTransfer(raw);
        Assert.Equal(InvitationDirection.Unknown, transfer.Direction);
        Assert.Equal(InvitationStatus.Unknown, transfer.Status);
        Assert.Equal(raw, transfer.Value);
        Assert.Empty(TransferPresentation.DeletableHistoryIds([transfer]));
    }

    [Fact]
    public void ReceiverHistoryReadsOnlyAddedOrChangedTransfers()
    {
        var cache = new ReceiverRequestCache();
        var queries = new List<ulong>();
        ReceiverRequest[] Read(ulong id)
        {
            queries.Add(id);
            return [];
        }

        var first = new InvitationTransfer(Stored(1, "sharing"));
        var second = new InvitationTransfer(Stored(2, "sharing"));
        cache.Read([first], new HashSet<ulong>(), Read, force: false);
        cache.Read([first, second], new HashSet<ulong>(), Read, force: false);
        cache.Read([first, second], new HashSet<ulong> { 1 }, Read, force: false);
        cache.Read([first, new InvitationTransfer(Stored(2, "stopped"))], new HashSet<ulong>(), Read, force: false);
        Assert.Equal(new ulong[] { 1, 2, 1, 2 }, queries);
    }

    [Fact]
    public void TargetedProgressOnlyAppearsDuringByteWorkOrInterruption()
    {
        foreach (var state in Enum.GetValues<TargetedTransferState>())
        {
            Assert.Equal(state is TargetedTransferState.Connecting or TargetedTransferState.Transferring
                or TargetedTransferState.Interrupted, TransferPresentation.ShowsTargetedProgress(state, 100));
            Assert.False(TransferPresentation.ShowsTargetedProgress(state, 0));
        }
    }

    [Fact]
    public void PendingDeviceNamePrefersSavedThenEligibleThenRequestName()
    {
        CoreSnapshot Snapshot(SavedDevice[] devices, PairingEligibilitySummary[] eligible) =>
            new(null!, null!, [], devices, [], eligible, [], [], [], []);

        Assert.Equal("Site laptop", DeviceNames.For(Snapshot([], []), "peer", "Site laptop"));
        Assert.Equal("peer", DeviceNames.For(Snapshot([], []), "peer", null));
        Assert.Equal("Market stall", DeviceNames.For(
            Snapshot([], [new PairingEligibilitySummary("peer", "Market stall", DevicePlatform.Android, DeviceFormFactor.Unknown, "session", 1, 1, 2)]),
            "peer",
            "Site laptop"));
        Assert.Equal("Office", DeviceNames.For(
            Snapshot([new SavedDevice("peer", "Office", "Site laptop", DevicePlatform.Linux, DeviceFormFactor.Unknown, 1, 1)], []),
            "peer",
            "Site laptop"));
    }

    [Fact]
    public void IncomingPairingPromptNamesThePeerFromItsRequestWhenNoEligibilityRemains()
    {
        var relationships = new[]
        {
            new DeviceRelationship("peer", DeviceRelationshipState.PendingIncoming, 1, 1, 10, 20, "Site laptop", DevicePlatform.Linux, DeviceFormFactor.Unknown),
        };

        var prompt = PairingPromptPolicy.Next(relationships, [], new HashSet<string>());

        Assert.Equal(new PairingPromptCandidate(PairingPromptKind.IncomingRequest, "peer", "Site laptop", "pairing:peer:1"), prompt);
    }

    [Fact]
    public void PairingPromptsPrioritizeIncomingRequestsAndKeepDismissedEligibilityPending()
    {
        var relationships = new[]
        {
            new DeviceRelationship("older", DeviceRelationshipState.PendingIncoming, 1, 1, 10, 20, null, DevicePlatform.Unknown, DeviceFormFactor.Unknown),
            new DeviceRelationship("newer", DeviceRelationshipState.PendingIncoming, 3, 1, 10, 30, null, DevicePlatform.Unknown, DeviceFormFactor.Unknown),
        };
        var eligibilities = new[]
        {
            new PairingEligibilitySummary("eligible", "Phone", DevicePlatform.Unknown, DeviceFormFactor.Unknown, "session", 1, 40, 100),
            new PairingEligibilitySummary("newer", "Laptop", DevicePlatform.Unknown, DeviceFormFactor.Unknown, "incoming-session", 1, 25, 100),
        };

        var incoming = PairingPromptPolicy.Next(relationships, eligibilities, new HashSet<string>());
        Assert.Equal(PairingPromptKind.IncomingRequest, incoming?.Kind);
        Assert.Equal("newer", incoming?.PeerEndpointId);
        Assert.Equal("Laptop", incoming?.RemoteDisplayName);
        Assert.True(PairingPromptPolicy.IsPending(incoming!, relationships, eligibilities));

        var deferredIncoming = PairingPromptPolicy.Next(relationships, eligibilities, new HashSet<string>
        {
            "pairing:older:1",
            "pairing:newer:3",
        });
        Assert.Equal(PairingPromptKind.Eligibility, deferredIncoming?.Kind);
        Assert.Equal("eligible", deferredIncoming?.PeerEndpointId);
        Assert.True(PairingPromptPolicy.IsPending(deferredIncoming!, relationships, eligibilities));
        Assert.False(PairingPromptPolicy.IsPending(deferredIncoming!, relationships, []));

        var onlyEligibility = PairingPromptPolicy.Next([], eligibilities, new HashSet<string>
        {
            "eligibility:eligible",
            "eligibility:newer",
        });
        Assert.Null(onlyEligibility);
        Assert.True(PairingPromptPolicy.HasPending([], [], [], eligibilities));
        Assert.False(PairingPromptPolicy.HasPending([], [], [], []));
    }

    [Fact]
    public void InvitationRejectsMalformedUtf8AndOversizedFiles()
    {
        Assert.Throws<DecoderFallbackException>(() => InvitationDocument.Decode([0xff, 0xfe]));
        Assert.Throws<InvalidDataException>(() => InvitationDocument.Decode(new byte[InvitationDocument.MaximumBytes + 1]));
        Assert.Throws<InvalidDataException>(() => InvitationDocument.Decode(" \n"u8));
        Assert.Equal("invitation-é", InvitationDocument.Decode(Encoding.UTF8.GetBytes("invitation-é")));
    }

    [Fact]
    public void PickerCancellationAndInvalidSelectionsPreserveDraft()
    {
        var draft = new TransferDraft();
        var files = new[] { new DraftSource("a", "a", false, 1), new DraftSource("b", "b", false, 2) };
        draft.Select(files, count => $"{count} files");
        draft.Rename("My selection");
        draft.Select([], _ => "unused");
        Assert.Throws<InvalidDataException>(() => draft.Select([files[0], new("folder", "folder", true, null)], _ => "unused"));
        Assert.Equal(files, draft.Sources);
        Assert.Equal("My selection", draft.Name);
        draft.Remove(files[0], count => $"{count} files");
        Assert.Equal("My selection", draft.Name);
    }

    [Fact]
    public void AutomaticNamesFollowSelectionUntilEdited()
    {
        var draft = new TransferDraft();
        var files = new[] { new DraftSource("a", "a", false, 1), new DraftSource("b", "b", false, 2) };
        draft.Select(files, count => $"{count} files");
        Assert.Equal("2 files", draft.Name);
        draft.Remove(files[0], _ => "unused");
        Assert.Equal("b", draft.Name);
        draft.Remove(files[1], _ => "unused");
        Assert.Empty(draft.Name);
    }

    [Fact]
    public void ClearingDraftRestoresAutomaticNaming()
    {
        var draft = new TransferDraft();
        draft.Select([new("a", "a", false, 1)], _ => "unused");
        draft.Rename("Custom"); draft.Clear();
        draft.Select([new("b", "b", false, 1)], _ => "unused");
        Assert.Equal("b", draft.Name);
    }

    [Fact]
    public void SenderActivityIsOnlyThatReceiversLiveRequestsOnThatShare()
    {
        static SenderProgress Sample(TransferIdentity transfer, string receiver, ulong request, ulong bytes) =>
            new(transfer, receiver, 1, request, bytes);
        var samples = new[]
        {
            Sample(new TransferIdentity.Invitation(7), "key-a", 1, 40),
            Sample(new TransferIdentity.Invitation(7), "key-a", 2, 5),
            Sample(new TransferIdentity.Invitation(7), "key-b", 1, 90),
            Sample(new TransferIdentity.Invitation(8), "key-a", 1, 70),
            // A targeted transfer is a different identity even with a similar-looking ID.
            Sample(new TransferIdentity.Targeted("7"), "key-a", 1, 60),
        };
        Assert.Equal(45UL, TransferPresentation.SenderActivityBytes(samples, 7, "key-a"));
        Assert.Null(TransferPresentation.SenderActivityBytes(samples, 7, "key-c"));
        Assert.Null(TransferPresentation.SenderActivityBytes([], 7, "key-a"));
    }

    [Fact]
    public void ProgressAcceptsRustByteAliasesAndRejectsInvalidData()
    {
        var valid = Event("download", "progress", "{\"downloaded\":25,\"total_size\":100,\"file_name\":\"résumé.txt\"}");
        var result = TransferPresentation.Progress([valid], 7, "receive", 100);
        Assert.NotNull(result); Assert.Equal(.25, result.Fraction); Assert.Equal("progress_downloading", result.LabelKey); Assert.Equal("résumé.txt", result.FileName);
        var malformed = Event("download", "progress", "not json");
        Assert.Null(TransferPresentation.Progress([malformed, Event("lifecycle", "done", "{}")], 7, "receive", 100));
    }

    [Fact]
    public void ImportsKotlinPreferencesIncludingStrictRelayPolicy()
    {
        var receiveDirectory = Path.Combine(Path.GetTempPath(), "Reçus");
        var bytes = Preference("username", "Élodie").Concat(Preference("receive_folder_value", receiveDirectory))
            .Concat(Preference("relay_mode", "StrictCustom")).Concat(Preference("relay_urls", "https://relay.example.com"))
            .Concat(Preference("theme_mode", "Dark")).ToArray();
        var result = AppPreferences.ImportLegacy(bytes);
        Assert.Equal("Élodie", result.Username);
        Assert.Equal(receiveDirectory, result.ReceiveDirectory);
        Assert.Equal("Dark", result.Theme);
        Assert.Equal(CoreRelayMode.StrictCustom, result.NetworkConfiguration.mode);
        Assert.Equal(["https://relay.example.com"], result.NetworkConfiguration.relayUrls);
    }

    [Fact]
    public void DamagedPreferencesNeverFallBackToPublicRelays()
    {
        Assert.Throws<InvalidDataException>(() => AppPreferences.ImportLegacy([10, 127, 8]));
        Assert.Throws<InvalidDataException>(() => AppPreferences.ImportLegacy(Preference("relay_mode", "UnknownMode")));
        Assert.Throws<InvalidDataException>(() => AppPreferences.ImportLegacy(Preference("relay_mode", "99")));
        var name = Encoding.UTF8.GetBytes("relay_mode");
        byte[] wrongType = [10, (byte)(name.Length + 6), 10, (byte)name.Length, .. name, 18, 2, 8, 1];
        Assert.Throws<InvalidDataException>(() => AppPreferences.ImportLegacy(wrongType));
    }

    [Fact]
    public void BlankLegacyUsernameUsesDefaultAndPreservesOtherPreferences()
    {
        var bytes = Preference("username", "  ").Concat(Preference("theme_mode", "Dark")).ToArray();

        var result = AppPreferences.ImportLegacy(bytes);

        Assert.Equal(new AppPreferences().Username, result.Username);
        Assert.Equal("Dark", result.Theme);
    }

    [Fact]
    public void RelaySettingsRetainAndNormalizeCustomServers()
    {
        string[] retained = ["https://saved.example.com"];
        Assert.True(RelaySettingsPolicy.TryNormalize(CoreRelayMode.Automatic, [], retained, out var automatic));
        Assert.Equal(retained, automatic);

        Assert.True(RelaySettingsPolicy.TryNormalize(
            CoreRelayMode.StrictCustom,
            [" HTTPS://Relay.Example.COM:443/ ", "https://[2001:DB8::1]:8443"],
            retained,
            out var custom));
        Assert.Equal(["https://relay.example.com", "https://[2001:db8::1]:8443"], custom);

        Assert.False(RelaySettingsPolicy.TryNormalize(
            CoreRelayMode.CustomWithDirectFallback,
            ["https://relay.example.com", "https://RELAY.example.com:443/"],
            retained,
            out _));
        Assert.False(RelaySettingsPolicy.TryNormalize(CoreRelayMode.StrictCustom, ["https://relay.example.com/path"], retained, out _));
        Assert.False(RelaySettingsPolicy.TryNormalize(CoreRelayMode.StrictCustom, ["https://user@relay.example.com"], retained, out _));
        Assert.False(RelaySettingsPolicy.TryNormalize(CoreRelayMode.StrictCustom, ["http://relay.example.com"], retained, out _));
    }

    [Fact]
    public void HistoryListsFinishedTransfersInBothDirectionsNewestFirst()
    {
        static InvitationTransfer At(ulong id, string direction, string status, long updated) => new(new StoredTransfer(
            id.ToString(), id, null, direction, status, "Transfer", null, null, 1, 1, TransferAccessMode.ApprovalRequired, 0, updated));
        var all = new[]
        {
            At(1, "send", "done", 10), At(2, "send", "sharing", 99), At(3, "receive", "failed", 30),
            At(4, "receive", "receiving", 98), At(5, "send", "stopped", 20), At(6, "receive", "cancelled", 40),
            At(7, "send", "importing", 97), At(8, "send", "cancelled", 5), At(9, "sideways", "done", 50),
        };
        Assert.Equal([6UL, 3UL, 5UL, 1UL, 8UL], TransferPresentation.History(all).Select(transfer => transfer.Value.transferId));
    }

    [Fact]
    public void BulkHistoryDeletionKeepsOngoingTransfers()
    {
        var ordinary = new[]
        {
            Stored(1, "importing"), Stored(2, "sharing"), Stored(3, "receiving"),
            Stored(4, "done"), Stored(5, "cancelled"), Stored(6, "stopped"), Stored(7, "failed"),
        };
        Assert.Equal([4UL, 5UL, 6UL, 7UL], TransferPresentation.DeletableHistoryIds(ordinary.Select(transfer => new InvitationTransfer(transfer))));

        var targeted = new[]
        {
            Targeted("preparing", TargetedTransferState.Preparing),
            Targeted("offering", TargetedTransferState.Offering),
            Targeted("awaiting", TargetedTransferState.AwaitingApproval),
            Targeted("approved", TargetedTransferState.Approved),
            Targeted("connecting", TargetedTransferState.Connecting),
            Targeted("transferring", TargetedTransferState.Transferring),
            Targeted("interrupted", TargetedTransferState.Interrupted),
            Targeted("completed", TargetedTransferState.Completed),
            Targeted("declined", TargetedTransferState.Declined),
            Targeted("cancelled", TargetedTransferState.Cancelled),
            Targeted("failed", TargetedTransferState.Failed),
            Targeted("deleted", TargetedTransferState.Deleted),
        };
        Assert.Equal(
            ["completed", "declined", "cancelled", "failed"],
            TransferPresentation.DeletableTargetedHistoryIds(targeted));
    }

    [Fact]
    public void ActiveCountIncludesOnlyRunningInvitationAndDirectTransfers()
    {
        var transfers = new[] { "importing", "sharing", "receiving", "done", "cancelled", "stopped", "failed", "unknown" }
            .Select((status, index) => new InvitationTransfer(Stored((ulong)index, status)))
            .ToArray();
        var targeted = Enum.GetValues<TargetedTransferState>()
            .Select(state => Targeted(state.ToString(), state))
            .ToArray();
        Assert.Equal(3 + 6, TransferPresentation.ActiveCount(transfers, targeted));
        Assert.Equal(0, TransferPresentation.ActiveCount([], []));
    }

    [Fact]
    public void HomeListsSavedDeviceTransfersOnlyWhileTheyRun()
    {
        var targeted = Enum.GetValues<TargetedTransferState>()
            .Select(state => Targeted(state.ToString(), state))
            .ToArray();
        Assert.Equal(
            ["Approved", "AwaitingApproval", "Connecting", "Offering", "Preparing", "Transferring"],
            TransferPresentation.ActiveTargeted(targeted).Select(transfer => transfer.id).Order(StringComparer.Ordinal));
    }

    [Fact]
    public void DeviceAttentionCountsInterruptedAndAwaitingApprovalTransfers()
    {
        var targeted = Enum.GetValues<TargetedTransferState>()
            .Select(state => Targeted(state.ToString(), state))
            .Append(Targeted("second", TargetedTransferState.Interrupted))
            .ToArray();
        Assert.Equal((2, 1), TransferPresentation.DeviceAttention(targeted));
        Assert.Equal((0, 0), TransferPresentation.DeviceAttention([]));
    }

    [Fact]
    public async Task ForcedRefreshWaitsForAnOverlappingRefresh()
    {
        var gate = new RefreshGate();
        var firstStarted = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var releaseFirst = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var first = gate.RunAsync(false, async () =>
        {
            firstStarted.SetResult();
            await releaseFirst.Task;
        });
        await firstStarted.Task;

        var opportunisticRan = false;
        Assert.False(await gate.RunAsync(false, () =>
        {
            opportunisticRan = true;
            return Task.CompletedTask;
        }));

        var forcedRan = false;
        var forced = gate.RunAsync(true, () =>
        {
            forcedRan = true;
            return Task.CompletedTask;
        });
        await Task.Yield();
        Assert.False(forcedRan);

        releaseFirst.SetResult();
        Assert.True(await first);
        Assert.True(await forced);
        Assert.True(forcedRan);
        Assert.False(opportunisticRan);
    }

    [Fact]
    public async Task ClosingCanWaitForMaintenanceToFinish()
    {
        var gate = new MaintenanceGate();
        var started = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var release = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var maintenance = gate.RunAsync(async () =>
        {
            started.SetResult();
            await release.Task;
        });
        await started.Task;

        var closeWait = gate.WaitAsync();
        Assert.False(closeWait.IsCompleted);
        await Assert.ThrowsAsync<InvalidOperationException>(() => gate.RunAsync(() => Task.CompletedTask));

        release.SetResult();
        await maintenance;
        await closeWait;
    }

    [Fact]
    public async Task FailedPreferenceWriteRemainsVisibleUntilTheSameFieldSucceeds()
    {
        var tracker = new PreferenceWriteTracker();
        _ = tracker.Track(
            Task.FromException(new IOException("save failed")),
            PreferenceWriteScope.Username);

        var firstFailure = await Assert.ThrowsAsync<IOException>(tracker.FlushAsync);
        Assert.Equal("save failed", firstFailure.Message);
        await Assert.ThrowsAsync<IOException>(tracker.FlushAsync);

        await tracker.Track(Task.CompletedTask, PreferenceWriteScope.Theme);
        await Assert.ThrowsAsync<IOException>(tracker.FlushAsync);

        await tracker.Track(Task.CompletedTask, PreferenceWriteScope.Username);
        await tracker.FlushAsync();
    }

    [Fact]
    public async Task AFailureTheCallerReportedDoesNotRefuseClosing()
    {
        var tracker = new PreferenceWriteTracker();
        var relay = PreferenceWriteScope.RelayMode | PreferenceWriteScope.RelayUrls;

        await Assert.ThrowsAsync<IOException>(() => tracker.Track(
            Task.FromException(new IOException("relay restart failed")),
            relay,
            failureReportedByCaller: true));

        // Closing waits for writes but no longer rethrows one the person already saw.
        await tracker.FlushAsync();
        await tracker.FlushAsync();
    }

    [Fact]
    public async Task OlderPreferenceFailureCannotOverrideANewerSuccessfulWrite()
    {
        var tracker = new PreferenceWriteTracker();
        var older = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        _ = tracker.Track(older.Task, PreferenceWriteScope.Username);
        await tracker.Track(Task.CompletedTask, PreferenceWriteScope.Username);

        older.SetException(new IOException("obsolete failure"));
        await tracker.FlushAsync();
    }

    [Fact]
    public async Task AbandonedPreferenceLifetimeSuppressesAWriteTrackedAfterResolve()
    {
        var tracker = new PreferenceWriteTracker();
        var pageScope = PreferenceWriteScope.Username | PreferenceWriteScope.ReceiveDirectory;
        using var lifetime = new CancellationTokenSource();

        lifetime.Cancel();
        tracker.Resolve(pageScope);
        _ = tracker.Track(
            Task.FromException(new IOException("discarded failure")),
            pageScope,
            lifetime.Token);

        await tracker.FlushAsync();
    }

    [Fact]
    public async Task NavigationQueuesLatestPreferenceWriteBeforeAbandonment()
    {
        var tracker = new PreferenceWriteTracker();
        var active = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var latest = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        using var lifetime = new CancellationTokenSource();
        _ = tracker.Track(active.Task, PreferenceWriteScope.Username, lifetime.Token);
        _ = tracker.Track(latest.Task, PreferenceWriteScope.Username, lifetime.Token);

        lifetime.Cancel();
        tracker.Resolve(PreferenceWriteScope.Username);
        var flush = tracker.FlushAsync();

        Assert.False(flush.IsCompleted);
        active.SetResult();
        await Task.Yield();
        Assert.False(flush.IsCompleted);
        latest.SetException(new IOException("discarded failure"));
        await flush;
    }

    [Fact]
    public async Task AbandonedPreferenceLifetimeCannotHideANewerActiveFailure()
    {
        var tracker = new PreferenceWriteTracker();
        using var lifetime = new CancellationTokenSource();
        lifetime.Cancel();
        tracker.Resolve(PreferenceWriteScope.Username);
        _ = tracker.Track(Task.CompletedTask, PreferenceWriteScope.Username, lifetime.Token);
        _ = tracker.Track(
            Task.FromException(new IOException("active failure")),
            PreferenceWriteScope.Username);

        var failure = await Assert.ThrowsAsync<IOException>(tracker.FlushAsync);
        Assert.Equal("active failure", failure.Message);
    }

    [Fact]
    public async Task PendingPreferenceScopeRequiresACompensatingNoOpWrite()
    {
        var tracker = new PreferenceWriteTracker();
        var pending = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        _ = tracker.Track(pending.Task, PreferenceWriteScope.Username);

        Assert.True(tracker.HasPending(PreferenceWriteScope.Username));
        Assert.True(tracker.HasPending(PreferenceWriteScope.Username | PreferenceWriteScope.ReceiveDirectory));
        Assert.False(tracker.HasPending(PreferenceWriteScope.Theme));

        pending.SetResult();
        await tracker.FlushAsync();
        Assert.False(tracker.HasPending(PreferenceWriteScope.Username));
    }

    [Fact]
    public async Task PausedPreferenceAdmissionRejectsNewWritesUntilResumed()
    {
        var admission = new PreferenceWriteAdmission();
        var starts = 0;
        Task Start() => admission.Start(() =>
        {
            starts++;
            return Task.CompletedTask;
        });

        await Start();
        admission.Pause();
        await Assert.ThrowsAsync<InvalidOperationException>(Start);
        Assert.Equal(1, starts);

        admission.Resume();
        await Start();
        Assert.Equal(2, starts);
    }

    [Theory]
    [InlineData(true, false, false, true)]
    [InlineData(false, false, false, false)]
    [InlineData(true, true, false, false)]
    [InlineData(true, false, true, false)]
    public void WindowNavigationRequiresAnInteractiveRuntime(
        bool ready,
        bool maintaining,
        bool closing,
        bool expected)
    {
        Assert.Equal(expected, WindowInteractionPolicy.AllowsNavigation(ready, maintaining, closing));
    }

    [Theory]
    [InlineData(true, false, false, false, true)]
    [InlineData(false, false, false, false, false)]
    [InlineData(true, true, false, false, false)]
    [InlineData(true, false, true, false, false)]
    [InlineData(true, false, false, true, false)]
    public void HistoryShortcutNeverInterruptsWork(
        bool navigable,
        bool dialogOpen,
        bool receiving,
        bool preparingShare,
        bool expected)
    {
        Assert.Equal(expected, WindowInteractionPolicy.AllowsHistoryShortcut(navigable, dialogOpen, receiving, preparingShare));
    }

    [Theory]
    [InlineData("")]
    [InlineData("{\"RelayMode\":1,\"RelayUrls\":null}")]
    public void InvalidNativePreferencesArePreservedAndStartupRecovers(string contents)
    {
        var directory = Path.Combine(Path.GetTempPath(), "vnidrop-preferences-test", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        var path = Path.Combine(directory, "windows-preferences.json");
        try
        {
            File.WriteAllText(path, contents);
            var recovered = AppPreferences.Load(directory);
            Assert.Equal(CoreRelayMode.LocalOnly, recovered.NetworkConfiguration.mode);
            Assert.Equal(contents, File.ReadAllText(Assert.Single(Directory.GetFiles(directory, "*.invalid"))));
            Assert.Equal(CoreRelayMode.LocalOnly, AppPreferences.Load(directory).NetworkConfiguration.mode);
            Assert.Empty(Directory.GetFiles(directory, "*.tmp"));
        }
        finally { Directory.Delete(directory, recursive: true); }
    }

    [Fact]
    public void InvalidLegacyPreferencesArePreservedAndStartupRecovers()
    {
        var directory = Path.Combine(Path.GetTempPath(), "vnidrop-preferences-test", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        var path = Path.Combine(directory, "app_preferences.preferences_pb");
        try
        {
            byte[] contents = [10, 127, 8];
            File.WriteAllBytes(path, contents);
            Assert.Equal(CoreRelayMode.LocalOnly, AppPreferences.Load(directory).NetworkConfiguration.mode);
            Assert.Equal(contents, File.ReadAllBytes(path));
            Assert.Equal(CoreRelayMode.LocalOnly, AppPreferences.Load(directory).NetworkConfiguration.mode);
        }
        finally { Directory.Delete(directory, recursive: true); }
    }

    [Fact]
    public void ProfileArgumentsCannotBecomeInvitations()
    {
        var result = LaunchOptions.Parse(["--profile", "profile.vnd", "invitation.vnd", "invitation.vnd"]);
        Assert.Equal(Path.GetFullPath("profile.vnd"), result.Profile);
        Assert.Equal([Path.GetFullPath("invitation.vnd")], result.Invitations);
        Assert.Throws<ArgumentException>(() => LaunchOptions.Parse(["--profile"]));
    }

    [Theory]
    [InlineData(false, "----AppNotificationActivated:", false)]
    [InlineData(true, "----AppNotificationActivated:", true)]
    [InlineData(false, "invitation.vnd", true)]
    public void ActivationArgumentsRequireNotificationRegistrationOnlyForNotificationLaunches(bool available, string argument, bool shouldRead)
    {
        var options = LaunchOptions.Parse([argument]);
        var called = false;
        var expected = new object();
        var actual = options.ReadActivation(available, () => { called = true; return expected; });
        Assert.Equal(shouldRead, called);
        Assert.Same(shouldRead ? expected : null, actual);
    }

    [Theory]
    [InlineData(0, "fr-FR", "one")]
    [InlineData(1, "en-US", "one")]
    [InlineData(2, "en-US", "other")]
    [InlineData(1, "pl-PL", "one")]
    [InlineData(12, "pl-PL", "many")]
    [InlineData(22, "pl-PL", "few")]
    [InlineData(21, "ru-RU", "one")]
    [InlineData(11, "ru-RU", "many")]
    public void FileCountsUseLanguagePluralRules(int count, string language, string category) => Assert.Equal(category, FileCountPlural.Category((ulong)count, language));

    [Fact]
    public async Task FailedSubmissionRetainsEditableSources()
    {
        await using var session = new CoreSession(Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString("N")));
        var draft = new TransferDraft();
        draft.Select([new("missing", "missing", false, 1)], _ => "unused");
        draft.Rename("Keep me");
        await Assert.ThrowsAsync<InvalidOperationException>(() => draft.SubmitAsync(session, "Sender", true));
        Assert.False(draft.IsSubmitting);
        Assert.Equal("Keep me", draft.Name);
        Assert.Single(draft.Sources);
        draft.Rename("Retry");
        Assert.Equal("Retry", draft.Name);
    }

    private static byte[] Preference(string key, string value)
    {
        var name = Encoding.UTF8.GetBytes(key); var text = Encoding.UTF8.GetBytes(value);
        byte[] entry = [10, (byte)name.Length, .. name, 18, (byte)(text.Length + 2), 42, (byte)text.Length, .. text];
        return [10, (byte)entry.Length, .. entry];
    }

    private static CoreEvent Event(string phase, string kind, string data) => new("id-" + kind, 1, 1, "transfer", 7, "receive", phase, kind, data);

    private static StoredTransfer Stored(ulong id, string status) => new(
        id.ToString(), id, null, "send", status, "Transfer", null, null, 1, 1,
        TransferAccessMode.ApprovalRequired, 0, 0);

    private static TargetedTransfer Targeted(string id, TargetedTransferState state) => new(
        id, TargetedTransferRole.Sender, "sender", "receiver", "manifest", "Transfer", 1, 1, 0, state, 0, 0);
}
