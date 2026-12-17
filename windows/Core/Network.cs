using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace LanClip.Core;

public static class NetworkGuard
{
    /// <summary>True for loopback, RFC1918, link-local, CGNAT/Tailscale and IPv6 ULA ranges.</summary>
    public static bool IsLocalOrPrivate(IPAddress? address)
    {
        if (address is null) return false;
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        if (IPAddress.IsLoopback(address)) return true;

        if (address.AddressFamily == AddressFamily.InterNetwork)
        {
            var b = address.GetAddressBytes();
            return b[0] == 10
                || b[0] == 127
                || (b[0] == 172 && b[1] >= 16 && b[1] <= 31)
                || (b[0] == 192 && b[1] == 168)
                || (b[0] == 169 && b[1] == 254)
                || (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
        }

        if (address.AddressFamily == AddressFamily.InterNetworkV6)
        {
            if (address.IsIPv6LinkLocal) return true;
            if (address.IsIPv6SiteLocal || address.IsIPv6Multicast) return false;
            var b = address.GetAddressBytes();
            return (b[0] & 0xFE) == 0xFC;
        }

        return false;
    }
}

public sealed record NetworkAddressEntry(string Address, string AdapterName, string AdapterDescription, NetworkInterfaceType InterfaceType)
{
    public override string ToString() => Address;
}

public static class NetworkAddresses
{
    private static readonly string[] VirtualMarkers =
    {
        "vethernet", "hyper-v", "vmware", "virtualbox", "wsl", "loopback", "tap-windows",
        "openvpn", "zerotier", "tailscale", "bluetooth", "teredo", "isatap",
    };

    public static List<NetworkAddressEntry> GetCandidates()
    {
        var result = new List<NetworkAddressEntry>();
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up) continue;
                if (nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;

                var identity = $"{nic.Name} {nic.Description}".ToLowerInvariant();
                if (VirtualMarkers.Any(identity.Contains)) continue;

                IPInterfaceProperties properties;
                try
                {
                    properties = nic.GetIPProperties();
                }
                catch
                {
                    continue;
                }

                foreach (var unicast in properties.UnicastAddresses)
                {
                    if (unicast.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    var ip = unicast.Address.ToString();
                    if (ip.StartsWith("127.", StringComparison.Ordinal) || ip.StartsWith("169.254.", StringComparison.Ordinal)) continue;
                    if (!NetworkGuard.IsLocalOrPrivate(unicast.Address)) continue;
                    if (result.Any(x => x.Address == ip)) continue;
                    result.Add(new NetworkAddressEntry(ip, nic.Name, nic.Description, nic.NetworkInterfaceType));
                }
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"network address enumeration failed: {ex.GetType().Name}: {ex.Message}");
        }

        return result
            .OrderBy(Score)
            .ThenBy(x => x.Address, StringComparer.Ordinal)
            .ToList();
    }

    private static int Score(NetworkAddressEntry entry)
    {
        var score = 100;
        var name = entry.AdapterName.ToLowerInvariant();
        var description = entry.AdapterDescription.ToLowerInvariant();
        if (entry.Address == "192.168.137.1") score -= 80; // Windows Mobile Hotspot default gateway
        if (entry.Address.StartsWith("192.168.43.", StringComparison.Ordinal)) score -= 30; // common phone hotspot subnet
        if (description.Contains("wi-fi direct") || name.Contains("local area connection*") || name.Contains("本地连接*")) score -= 35;
        if (entry.InterfaceType == NetworkInterfaceType.Wireless80211) score -= 20;
        if (name.Contains("wlan") || name.Contains("wi-fi") || name.Contains("wifi") || name.Contains("wireless")) score -= 15;
        if (entry.InterfaceType == NetworkInterfaceType.Ethernet) score -= 5;
        if (description.Contains("virtual") || description.Contains("virtual")) score += 10;
        return score;
    }
}
