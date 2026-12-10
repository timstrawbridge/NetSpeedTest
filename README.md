# LAN Speed Test for Windows 10

A small, offline TCP throughput tester for two Windows computers on the same LAN.
It uses Windows PowerShell and the .NET Framework already included with Windows 10.
No internet connection, installer, or third-party executable is required.

## Files

- `lan-speedtest.bat` - command-line launcher
- `lan-speedtest.ps1` - test engine
- `lan-speedtest-results.csv` - created automatically after client tests

## 1. Prepare the server computer

1. Extract this folder on both computers.
2. On the server computer, open Command Prompt in this folder.
3. Run:

   ```cmd
   lan-speedtest.bat server
   ```

The server listens on TCP port 5001.

Find its IPv4 address with:

```cmd
ipconfig
```

Use the IPv4 address of the network adapter connected to the LAN.

## 2. Allow the test through Windows Firewall

On the server computer, open **PowerShell as Administrator** and run:

```powershell
New-NetFirewallRule -DisplayName "LAN Speed Test TCP 5001" -Direction Inbound -Protocol TCP -LocalPort 5001 -Action Allow -Profile Private
```

Only create this rule on a trusted private network. To remove it later:

```powershell
Remove-NetFirewallRule -DisplayName "LAN Speed Test TCP 5001"
```

## 3. Run a test from the client computer

In Command Prompt, open the extracted folder and run:

```cmd
lan-speedtest.bat client 192.168.1.100
```

Replace `192.168.1.100` with the server computer's IPv4 address.

Optional duration and stream count:

```cmd
lan-speedtest.bat client 192.168.1.100 30 8
```

This runs each direction for 30 seconds using 8 parallel TCP streams.

Recommended starting point: 15 seconds and 4 streams. If results are inconsistent, compare 1, 4, and 8 streams.

## What is measured

- Upload: client to server
- Download: server to client
- Latency: TCP request/response round-trip time
- Jitter: mean absolute change between consecutive latency samples
- Adapter link speed: reported by Windows on the client

Results are appended to `lan-speedtest-results.csv` in the tool folder.

## Notes and limitations

- This measures TCP application throughput, not raw Ethernet line rate.
- TCP throughput depends on NICs, switches, cabling, CPU load, drivers, and TCP settings.
- The displayed link speed is the negotiated adapter speed, not a guaranteed throughput result.
- Packet loss is not reported: TCP retransmits lost data, so this tool does not provide a reliable packet-loss percentage.
- Latency is measured over a short TCP exchange and is not equivalent to ICMP ping.
- The server must remain running during the test.
- The first test may be affected by antivirus scanning, power management, or other traffic.
- This initial version targets Windows PowerShell 5.1 and Windows 10.

## Troubleshooting

- **Cannot communicate with server:** verify both computers are on the LAN, use the server's correct IPv4 address, and check the firewall rule.
- **Connection refused:** make sure the server window is still running and listening on port 5001.
- **Very low throughput:** try more streams, check negotiated link speed with `Get-NetAdapter`, and verify both ends are wired if you expect gigabit performance.
- **Wi-Fi results vary:** run several tests; wireless interference and signal quality can cause large changes.

