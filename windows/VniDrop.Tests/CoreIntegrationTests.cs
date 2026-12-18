using System.Diagnostics;
using VniDrop.Core;
using VniDrop.Native;
using Xunit;

namespace VniDrop.Tests;

public sealed class CoreIntegrationTests : IAsyncLifetime
{
    private readonly string directory = Path.Combine(Path.GetTempPath(), "vnidrop-windows-tests", Guid.NewGuid().ToString("N"));
    private CoreSession sender = null!;
    private CoreSession receiver = null!;

    public async Task InitializeAsync()
    {
        Directory.CreateDirectory(directory);
        sender = new(Path.Combine(directory, "sender")); receiver = new(Path.Combine(directory, "receiver"));
        await sender.InitializeAsync(new(CoreRelayMode.LocalOnly, []));
        await receiver.InitializeAsync(new(CoreRelayMode.LocalOnly, []));
    }

    [Fact]
    public async Task FolderTransferPreservesExistingFilesAndReportsNumberedCopies()
    {
        var source = Path.Combine(directory, "Photos été"); Directory.CreateDirectory(source);
        var contents = Enumerable.Range(0, 8192).Select(i => (byte)(i % 251)).ToArray();
        await File.WriteAllBytesAsync(Path.Combine(source, "photo-é.bin"), contents);
        await File.WriteAllTextAsync(Path.Combine(source, "empty.txt"), "");
        var share = await sender.RunAsync(c => c.ShareFiles([new(SourceKind.Path, source, null, true)], new(41, "Photos été", "Windows", TransferAccessMode.Public)));
        GC.Collect(); GC.WaitForPendingFinalizers();
        var destination = Path.Combine(directory, "received");
        await receiver.RunAsync(c => c.Receive(share.ticket, destination, "Receiver")).WaitAsync(TimeSpan.FromSeconds(30));
        var artifacts = await receiver.RunAsync(c => c.ListReceivedArtifacts());
        var file = Assert.Single(artifacts, a => a.relativePath.EndsWith("photo-é.bin"));
        Assert.Equal(contents, await File.ReadAllBytesAsync(file.locator));
        Assert.Equal("done", Assert.Single((await receiver.SnapshotAsync()).Transfers).Value.status);
        Assert.Contains(receiver.DrainEvents(), e => e.transferId == 41);
        await using var another = new CoreSession(Path.Combine(directory, "another"));
        await another.InitializeAsync(new(CoreRelayMode.LocalOnly, []));
        await File.WriteAllTextAsync(file.locator, "local edit");
        await another.RunAsync(c => c.Receive(share.ticket, destination, "Another")).WaitAsync(TimeSpan.FromSeconds(30));
        var copies = await another.RunAsync(c => c.ListReceivedArtifacts());
        var copy = Assert.Single(copies, a => a.relativePath == file.relativePath);
        Assert.Equal(Path.Combine(Path.GetDirectoryName(file.locator)!, "photo-é 2.bin"), copy.locator);
        Assert.Equal("local edit", await File.ReadAllTextAsync(file.locator));
        Assert.Equal(contents, await File.ReadAllBytesAsync(copy.locator));
        Assert.Equal("done", Assert.Single((await another.SnapshotAsync()).Transfers).Value.status);
    }

    [Fact]
    public async Task SharedInvitationRemainsAValidTicketAfterHandoffAndStagingShutdown()
    {
        var source = Path.Combine(directory, "invitation.txt");
        await File.WriteAllTextAsync(source, "Shared invitation contents");
        var share = await sender.RunAsync(c => c.ShareFiles([new(SourceKind.Path, source, null, false)],
            new(46, "Holiday photos", "Sender", TransferAccessMode.Public)));
        string path;
        using (var staging = new ShareStagingStore(Path.Combine(directory, "share-staging"), Environment.ProcessId))
        {
            path = staging.CreatePayloadPath(InvitationDocument.FileName("Holiday photos"));
            await File.WriteAllTextAsync(path, share.ticket);
        }

        var ticket = await InvitationDocument.ReadAsync(path);
        Assert.Equal(share.ticket, ticket);
        await receiver.RunAsync(c => c.InspectTicket(ticket));
        await receiver.RunAsync(c => c.Receive(ticket, Path.Combine(directory, "shared-invitation"), "Receiver"))
            .WaitAsync(TimeSpan.FromSeconds(30));
        var artifact = Assert.Single(await receiver.RunAsync(c => c.ListReceivedArtifacts()));
        Assert.Equal("Shared invitation contents", await File.ReadAllTextAsync(artifact.locator));
    }

    [Fact]
    public async Task CancelReachesCoreWhileReceiveWaitsForApproval()
    {
        var source = Path.Combine(directory, "approval.txt"); await File.WriteAllTextAsync(source, "approval required");
        var share = await sender.RunAsync(c => c.ShareFiles([new(SourceKind.Path, source, null, false)], new(42, "Approval", null, TransferAccessMode.ApprovalRequired)));
        var receiving = receiver.RunAsync(c => c.Receive(share.ticket, Path.Combine(directory, "received"), "Receiver"));
        await UntilAsync(async () => (await sender.RunAsync(c => c.ListReceiverRequests(42))).Any(r => r.status == "requested"), "Receiver never requested approval");
        await receiver.RunAsync(c => c.CancelTransfer(42)).WaitAsync(TimeSpan.FromSeconds(10));
        await Assert.ThrowsAnyAsync<Exception>(() => receiving.WaitAsync(TimeSpan.FromSeconds(10)));
        Assert.Equal("cancelled", Assert.Single((await receiver.SnapshotAsync()).Transfers).Value.status);
        Assert.Empty(await receiver.RunAsync(c => c.ListReceivedArtifacts()));
    }

    [Fact]
    public async Task SavedDeviceAndTargetedTransferUseCoreOwnedApprovalAndIdentity()
    {
        var source = Path.Combine(directory, "hello.txt"); await File.WriteAllTextAsync(source, "Hello from WinUI");
        var share = await sender.RunAsync(c => c.ShareFiles([new(SourceKind.Path, source, null, false)], new(43, "Hello", "Sender", TransferAccessMode.Public)));
        await receiver.RunAsync(c => c.Receive(share.ticket, Path.Combine(directory, "first"), "Receiver"));
        var receiverId = (await receiver.RunAsync(c => c.Status())).endpointId;
        var senderId = (await sender.RunAsync(c => c.Status())).endpointId;
        await UntilAsync(async () => (await sender.RunAsync(c => c.ListPairingEligibilities())).Any(e => e.peerEndpointId == receiverId), "Pairing eligibility was not published");
        Assert.True(await sender.RunAsync(c => c.RequestSavedDevicePairing(receiverId)));
        await UntilAsync(async () => (await receiver.RunAsync(c => c.ListDeviceRelationships())).Any(r => r.state == DeviceRelationshipState.PendingIncoming), "Pairing request did not arrive");
        Assert.True(await receiver.RunAsync(c => c.RespondToDevicePairing(senderId, true)));
        await UntilAsync(async () => (await sender.RunAsync(c => c.ListSavedDevices())).Length == 1, "Pairing was not persisted");
        using var preparation = await sender.RunAsync(c => c.NewTargetedTransferPreparation(receiverId));
        var transfer = await sender.RunAsync(_ => preparation.Send([new(SourceKind.Path, source, null, false)], "Direct"));
        await UntilAsync(async () => (await receiver.RunAsync(c => c.ListPendingTargetedOffers())).Any(o => o.transferId == transfer.id), "Targeted offer did not arrive");
        var outcome = await receiver.RunAsync(c => c.RespondToTargetedOffer(transfer.id, true));
        Assert.IsType<TargetedOfferResponse.Approved>(outcome);
        await receiver.RunAsync(c => c.ReceiveTargetedTransfer(transfer.id, Path.Combine(directory, "targeted"))).WaitAsync(TimeSpan.FromSeconds(30));
        Assert.Equal(TargetedTransferState.Completed, (await receiver.RunAsync(c => c.GetTargetedTransfer(transfer.id)))!.state);
        Assert.Equal("Hello from WinUI", await File.ReadAllTextAsync(Directory.GetFiles(Path.Combine(directory, "targeted"), "hello.txt", SearchOption.AllDirectories).Single()));
        var obligations = (await sender.SnapshotAsync()).Obligations;
        var draft = new TransferDraft((await sender.RunAsync(c => c.ListSavedDevices())).Single());
        draft.Select([new(source, "hello.txt", false, 16)], _ => "Direct");
        var submitting = draft.SubmitAsync(sender, "Sender", true);
        draft.CancelPreparation();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => submitting.WaitAsync(TimeSpan.FromSeconds(15)));
        Assert.False(draft.IsSubmitting);
        var after = (await sender.SnapshotAsync()).Obligations;
        Assert.Equal(0ul, after.targetedPreparations);
        Assert.Equal(obligations.targetedProviderAvailability, after.targetedProviderAvailability);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task RemovingSavedDeviceUpdatesBothSnapshotsAndNotifiesRemoteSession(bool block)
    {
        var source = Path.Combine(directory, "pair.txt");
        await File.WriteAllTextAsync(source, "Pair these devices");
        var share = await sender.RunAsync(c => c.ShareFiles([new(SourceKind.Path, source, null, false)],
            new(45, "Pair", "Sender", TransferAccessMode.Public)));
        await receiver.RunAsync(c => c.Receive(share.ticket, Path.Combine(directory, "pairing"), "Receiver"));
        var receiverId = (await receiver.SnapshotAsync()).Status.endpointId;
        var senderId = (await sender.SnapshotAsync()).Status.endpointId;
        await UntilAsync(async () => (await sender.SnapshotAsync()).EligibleDevices.Any(e => e.peerEndpointId == receiverId), "No pairing eligibility");
        Assert.True(await sender.RunAsync(c => c.RequestSavedDevicePairing(receiverId)));
        await UntilAsync(async () => (await receiver.SnapshotAsync()).Relationships.Any(r => r.state == DeviceRelationshipState.PendingIncoming), "No pairing request");
        Assert.True(await receiver.RunAsync(c => c.RespondToDevicePairing(senderId, true)));
        await UntilAsync(async () => (await sender.SnapshotAsync()).Devices.Length == 1 && (await receiver.SnapshotAsync()).Devices.Length == 1, "Pairing did not complete");
        receiver.DrainEvents();
        var revision = receiver.Revision;

        await sender.RunAsync(c =>
        {
            if (block) c.BlockDevice(receiverId);
            else c.ForgetSavedDevice(receiverId);
        });

        Assert.Empty((await sender.SnapshotAsync()).Devices);
        await UntilAsync(async () => (await receiver.SnapshotAsync()).Devices.Length == 0, "The removed peer still lists the device");
        Assert.True(receiver.Revision > revision);
        Assert.Contains(receiver.DrainEvents(), e => e.kind == "relationship-changed");
        Assert.Empty((await receiver.SnapshotAsync()).Relationships);
        if (block)
        {
            Assert.Equal(new[] { receiverId }, (await sender.SnapshotAsync()).BlockedDevices);
            await sender.RunAsync(c => c.UnblockDevice(receiverId));
            Assert.Empty((await sender.SnapshotAsync()).Devices);
        }
    }

    [Fact]
    public async Task ShutdownReleasesProfileAndRetainsProtectedIdentity()
    {
        var identity = (await sender.RunAsync(c => c.Status())).endpointId;
        var path = sender.ProfileDirectory;
        await sender.DisposeAsync();
        await using var reopened = new CoreSession(path);
        await reopened.InitializeAsync(new(CoreRelayMode.LocalOnly, []));
        Assert.Equal(identity, (await reopened.RunAsync(c => c.Status())).endpointId);
    }

    [Fact]
    public async Task FailedPreferenceWriteRestoresPreviousRuntimeAndIdentity()
    {
        var profilePath = Path.Combine(directory, "preferences");
        await using var profile = new RuntimeProfile(profilePath);
        var preferences = new AppPreferences { RelayMode = CoreRelayMode.LocalOnly };
        await profile.InitializeAsync(preferences);
        var original = profile.Session;
        var identity = (await original.RunAsync(c => c.Status())).endpointId;
        Directory.CreateDirectory(Path.Combine(profilePath, "windows-preferences.json"));
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => profile.SavePreferencesAsync(preferences with { RelayUrls = ["https://unused.example"] }));
        Assert.NotSame(original, profile.Session);
        Assert.Equal(preferences, profile.Preferences);
        Assert.Equal(identity, (await profile.Session.RunAsync(c => c.Status())).endpointId);
    }

    [Fact]
    public async Task AFailedStrictStartCanStartWithAnotherModeAndSavesItOnlyThen()
    {
        var profilePath = Path.Combine(directory, "strict");
        await using var profile = new RuntimeProfile(profilePath);
        // A reserved name never resolves, so the only allowed relay is unreachable.
        var strict = new AppPreferences { RelayMode = CoreRelayMode.StrictCustom, RelayUrls = ["https://relay.invalid"] };
        strict.Save(profilePath);

        await Assert.ThrowsAnyAsync<Exception>(() => profile.InitializeAsync(strict));
        await Assert.ThrowsAnyAsync<Exception>(() => profile.StartWithNetworkAsync(strict));
        Assert.Equal(CoreRelayMode.StrictCustom, AppPreferences.Load(profilePath).RelayMode);

        await profile.StartWithNetworkAsync(strict with { RelayMode = CoreRelayMode.LocalOnly });

        Assert.True(profile.Session.IsAvailable);
        Assert.Equal(CoreRelayMode.LocalOnly, AppPreferences.Load(profilePath).RelayMode);
        Assert.Equal(["https://relay.invalid"], AppPreferences.Load(profilePath).RelayUrls);
    }

    [Fact]
    public async Task MaintenanceCannotStopAnAvailableShare()
    {
        await using var profile = new RuntimeProfile(Path.Combine(directory, "maintenance"));
        var preferences = new AppPreferences { RelayMode = CoreRelayMode.LocalOnly };
        await profile.InitializeAsync(preferences);
        var source = Path.Combine(directory, "keep-sharing.txt"); await File.WriteAllTextAsync(source, "keep sharing");
        await profile.Session.RunAsync(c => c.ShareFiles([new(SourceKind.Path, source, null, false)], new(44, "Keep sharing", null, TransferAccessMode.Public)));
        await Assert.ThrowsAsync<InvalidOperationException>(profile.ClearCacheAsync);
        await Assert.ThrowsAsync<InvalidOperationException>(() => profile.SavePreferencesAsync(preferences with { RelayMode = CoreRelayMode.Automatic }));
        Assert.Equal("sharing", Assert.Single((await profile.Session.SnapshotAsync()).Transfers).Value.status);
        Assert.Equal(preferences, profile.Preferences);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task CancellingDraftImmediatelyLeavesNoAvailableInvitationAndAllowsRetry(bool approval)
    {
        var source = Path.Combine(directory, "cancel-before-registration.bin");
        await File.WriteAllBytesAsync(source, new byte[1024 * 1024]);
        var draft = new TransferDraft();
        draft.Select([new(source, "cancel-before-registration.bin", false, 1024 * 1024)], _ => "Draft");
        var submitting = draft.SubmitAsync(sender, "Sender", approval);
        draft.CancelPreparation();
        draft.CancelPreparation();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => submitting.WaitAsync(TimeSpan.FromSeconds(15)));
        Assert.False(draft.IsSubmitting);
        var snapshot = await sender.SnapshotAsync();
        Assert.All(snapshot.Transfers, transfer => Assert.Contains(transfer.Value.status, new[] { "cancelled", "stopped" }));
        Assert.Equal(0ul, snapshot.Obligations.activeInvitationTransfers);
        Assert.Equal(0ul, snapshot.Obligations.invitationProviderAvailability);
        var retried = Assert.IsType<ShareResult>(await draft.SubmitAsync(sender, "Sender", approval));
        Assert.NotEmpty(retried.ticket);
        await sender.RunAsync(c => c.CancelTransfer(retried.transferId));
    }

    private static async Task UntilAsync(Func<Task<bool>> predicate, string message)
    {
        var deadline = Stopwatch.StartNew();
        while (deadline.Elapsed < TimeSpan.FromSeconds(20))
        {
            if (await predicate()) return;
            await Task.Delay(30);
        }
        Assert.Fail(message);
    }

    public async Task DisposeAsync()
    {
        if (sender is not null) await sender.DisposeAsync();
        if (receiver is not null) await receiver.DisposeAsync();
        var cleanup = Stopwatch.StartNew();
        while (true)
        {
            try { Directory.Delete(directory, true); break; }
            catch (IOException) when (cleanup.Elapsed < TimeSpan.FromSeconds(5)) { await Task.Delay(50); }
        }
    }
}
