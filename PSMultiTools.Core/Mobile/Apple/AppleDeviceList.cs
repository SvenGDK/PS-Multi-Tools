using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>The connected iPhones and iPads. It remembers their values for a while, because reading them needs an encrypted connection to the device.</summary>
public sealed class AppleDeviceList
{
    private static readonly TimeSpan Lifetime = TimeSpan.FromSeconds(8);
    private readonly Dictionary<HubDevice, (AppleDevice? Device, DateTime ReadAt)> known = [];

    /// <summary>Reads all values again the next time, for example after an installation.</summary>
    public void Forget() => known.Clear();

    /// <summary>The devices that are connected now. Null when the service for them does not run on this computer.</summary>
    public async Task<IReadOnlyList<AppleDevice>?> ReadAsync(CancellationToken token)
    {
        if (await DeviceHub.ListAsync(token).ConfigureAwait(false) is not { } connected) return null;
        foreach (var gone in known.Keys.Except(connected).ToList()) known.Remove(gone);
        foreach (var device in connected)
        {
            bool isNew = !known.TryGetValue(device, out var entry);
            if (!isNew && DateTime.UtcNow - entry.ReadAt < Lifetime) continue;
            AppleDevice? described = null;
            try { described = await DeviceSession.DescribeAsync(device, token).ConfigureAwait(false); }
            // A device that was unplugged a moment ago or that starts right now.
            catch (Exception ex) when (ex is UserException or IOException or InvalidDataException or TimeoutException) { if (isNew || entry.Device is not null) AppLog.Error($"{device.Udid} does not answer", ex); }
            known[device] = (described, DateTime.UtcNow);
        }
        return [.. connected.Select(d => known[d].Device).OfType<AppleDevice>()];
    }
}
