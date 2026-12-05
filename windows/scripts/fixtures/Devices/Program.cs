using VniDrop.Core;
using VniDrop.Native;

// Builds a Windows profile whose Devices page has every section populated, for UI review.
var root = Path.GetFullPath(args.Single());
if (Directory.Exists(root)) throw new ArgumentException("Use a new fixture directory.");
Directory.CreateDirectory(root);
var profile = Path.Combine(root, "devices");
new AppPreferences { Username = "Windows", RelayMode = CoreRelayMode.LocalOnly }.Save(profile);
await using var local = new CoreSession(profile);
await local.InitializeAsync(new(CoreRelayMode.LocalOnly, []));
var localId = (await local.RunAsync(c => c.Status())).endpointId;
var source = Path.Combine(root, "Studio renders.txt");
await File.WriteAllTextAsync(source, new string('x', 4096));
var share = await local.RunAsync(c => c.ShareFiles(
    [new(SourceKind.Path, source, null, false)],
    new(77, "Studio renders", "Windows", TransferAccessMode.Public)));

async Task Until(Func<Task<bool>> condition, string what)
{
    var deadline = DateTime.UtcNow.AddSeconds(20);
    while (!await condition())
    {
        if (DateTime.UtcNow > deadline) throw new TimeoutException(what);
        await Task.Delay(50);
    }
}

async Task<(CoreSession Peer, string Id)> ReceiveAsync(string name)
{
    var peer = new CoreSession(Path.Combine(root, name));
    await peer.InitializeAsync(new(CoreRelayMode.LocalOnly, []));
    var id = (await peer.RunAsync(c => c.Status())).endpointId;
    await peer.RunAsync(c => c.Receive(share.ticket, Path.Combine(root, "received-" + name), name)).WaitAsync(TimeSpan.FromSeconds(30));
    await Until(async () => (await local.RunAsync(c => c.ListPairingEligibilities())).Any(e => e.peerEndpointId == id), $"{name} eligibility");
    return (peer, id);
}

Task<bool> Relationship(CoreSession core, string peer, DeviceRelationshipState state) =>
    core.RunAsync(c => c.ListDeviceRelationships().Any(r => r.remoteEndpointId == peer && r.state == state));

var (saved, savedId) = await ReceiveAsync("Studio Mac");
await local.RunAsync(c => c.RequestSavedDevicePairing(savedId));
await Until(() => Relationship(saved, localId, DeviceRelationshipState.PendingIncoming), "saved pending");
await saved.RunAsync(c => c.RespondToDevicePairing(localId, true));
await Until(() => Relationship(local, savedId, DeviceRelationshipState.Saved), "saved");
await local.RunAsync(c => c.SetSavedDeviceLabel(savedId, "Studio"));
using (var preparation = await local.RunAsync(c => c.NewTargetedTransferPreparation(savedId)))
    await local.RunAsync(_ => preparation.Send([new(SourceKind.Path, source, null, false)], "Color grade v3")).WaitAsync(TimeSpan.FromSeconds(30));
await saved.DisposeAsync();
Console.WriteLine("Saved device ready");

var (waiting, waitingId) = await ReceiveAsync("Kitchen iPad");
await local.RunAsync(c => c.RequestSavedDevicePairing(waitingId));
await Until(() => Relationship(waiting, localId, DeviceRelationshipState.PendingIncoming), "outgoing pending");
await waiting.DisposeAsync();

var (eligible, _) = await ReceiveAsync("Pixel 8a");
await eligible.DisposeAsync();

var (blocked, blockedId) = await ReceiveAsync("Old laptop");
await local.RunAsync(c => c.DeclinePairingEligibility(blockedId));
await local.RunAsync(c => c.BlockDevice(blockedId));
await blocked.DisposeAsync();
Console.WriteLine($"QA profile: {profile}");
