param(
    [ValidateSet("server","client","help")]
    [string]$Mode = "help",
    [string]$HostName = "",
    [int]$Port = 5001,
    [int]$Duration = 15,
    [ValidateRange(1,64)]
    [int]$Streams = 4,
    [switch]$NoLog
)

$ErrorActionPreference = "Stop"

$source = @'
using System;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using System.Diagnostics;
using System.Collections.Generic;

public static class LanSpeedEngine {
    public static volatile bool StopServer = false;
    public static long UploadBytes = 0;
    public static long DownloadBytes = 0;
    static readonly int BufferSize = 1024 * 1024;

    public static void RunServer(int port) {
        StopServer = false;
        TcpListener listener = new TcpListener(IPAddress.Any, port);
        listener.Start(256);
        Console.WriteLine("Listening on TCP port " + port + ". Press Ctrl+C to stop.");
        while (!StopServer) {
            try {
                if (!listener.Pending()) { Thread.Sleep(50); continue; }
                TcpClient client = listener.AcceptTcpClient();
                client.NoDelay = true;
                ThreadPool.QueueUserWorkItem(delegate(object state) { HandleClient((TcpClient)state); }, client);
            } catch (SocketException) { if (!StopServer) throw; }
        }
        listener.Stop();
    }

    static void HandleClient(TcpClient client) {
        try {
            using (client) {
                NetworkStream s = client.GetStream();
                int mode = s.ReadByte();
                if (mode == 'P') {
                    byte[] b = new byte[8];
                    while (true) {
                        int n = ReadExact(s, b, 8);
                        if (n != 8) break;
                        s.Write(b, 0, 8);
                    }
                } else if (mode == 'U') {
                    byte[] b = new byte[BufferSize];
                    int n;
                    while ((n = s.Read(b, 0, b.Length)) > 0) Interlocked.Add(ref UploadBytes, n);
                } else if (mode == 'D') {
                    byte[] b = new byte[BufferSize];
                    new Random().NextBytes(b);
                    try {
                        while (true) s.Write(b, 0, b.Length);
                    } catch { }
                }
            }
        } catch { }
    }

    static int ReadExact(NetworkStream s, byte[] b, int count) {
        int offset = 0;
        while (offset < count) {
            int n = s.Read(b, offset, count - offset);
            if (n <= 0) return offset;
            offset += n;
        }
        return offset;
    }

    public static long TestDirection(string host, int port, int seconds, int streams, bool upload) {
        long startCount = upload ? Interlocked.Read(ref UploadBytes) : Interlocked.Read(ref DownloadBytes);
        List<TcpClient> clients = new List<TcpClient>();
        List<Thread> threads = new List<Thread>();
        byte[] buffer = new byte[BufferSize];
        new Random().NextBytes(buffer);
        ManualResetEvent start = new ManualResetEvent(false);
        for (int i=0; i<streams; i++) {
            TcpClient c = new TcpClient();
            c.NoDelay = true;
            c.SendBufferSize = BufferSize;
            c.ReceiveBufferSize = BufferSize;
            c.Connect(host, port);
            NetworkStream ns = c.GetStream();
            ns.WriteByte((byte)(upload ? 'U' : 'D'));
            clients.Add(c);
            Thread t = new Thread(delegate() {
                try {
                    start.WaitOne();
                    if (upload) {
                        while (true) ns.Write(buffer, 0, buffer.Length);
                    } else {
                        byte[] readBuffer = new byte[BufferSize];
                        while (true) {
                            int n = ns.Read(readBuffer, 0, readBuffer.Length);
                            if (n <= 0) break;
                            Interlocked.Add(ref DownloadBytes, n);
                        }
                    }
                } catch { }
            });
            t.IsBackground = true;
            t.Start();
            threads.Add(t);
        }
        Stopwatch sw = Stopwatch.StartNew();
        start.Set();
        Thread.Sleep(seconds * 1000);
        foreach (TcpClient c in clients) { try { c.Close(); } catch {} }
        foreach (Thread t in threads) t.Join(3000);
        sw.Stop();
        long endCount = upload ? Interlocked.Read(ref UploadBytes) : Interlocked.Read(ref DownloadBytes);
        return endCount - startCount;
    }

    public static double[] Ping(string host, int port, int count) {
        List<double> values = new List<double>();
        for (int i=0; i<count; i++) {
            try {
                using (TcpClient c = new TcpClient()) {
                    c.NoDelay = true;
                    c.Connect(host, port);
                    NetworkStream s = c.GetStream();
                    s.WriteByte((byte)'P');
                    byte[] b = BitConverter.GetBytes(i);
                    Stopwatch sw = Stopwatch.StartNew();
                    s.Write(b, 0, 8);
                    byte[] r = new byte[8];
                    int offset=0;
                    while (offset<8) { int n=s.Read(r,offset,8-offset); if(n<=0) throw new Exception(); offset+=n; }
                    sw.Stop();
                    values.Add(sw.Elapsed.TotalMilliseconds);
                }
            } catch { }
        }
        return values.ToArray();
    }
}
'@

Add-Type -TypeDefinition $source -Language CSharp

function Get-LinkInfo {
    try {
        Get-NetAdapter -Physical -ErrorAction Stop |
            Where-Object { $_.Status -eq "Up" } |
            Select-Object Name, InterfaceDescription, LinkSpeed, Status
    } catch { @() }
}

function Save-Result($direction, $mbps, $seconds, $streams, $host) {
    if ($NoLog) { return }
    $path = Join-Path $PSScriptRoot "lan-speedtest-results.csv"
    $row = [pscustomobject]@{
        Timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        Server = $host
        Direction = $direction
        Mbps = [math]::Round($mbps,2)
        DurationSeconds = $seconds
        Streams = $streams
    }
    if (Test-Path $path) { $row | Export-Csv -Path $path -NoTypeInformation -Append }
    else { $row | Export-Csv -Path $path -NoTypeInformation }
}

switch ($Mode) {
    "server" {
        Write-Host "`nLAN SPEED TEST - SERVER" -ForegroundColor Cyan
        Write-Host "Listening on port $Port (TCP)."
        Write-Host "Allow this port through Windows Firewall on a trusted private network."
        [LanSpeedEngine]::RunServer($Port)
    }
    "client" {
        if ([string]::IsNullOrWhiteSpace($HostName)) { throw "Specify the server with -HostName, e.g. -HostName 192.168.1.100" }
        if ($Duration -lt 5 -or $Duration -gt 300) { throw "Duration must be between 5 and 300 seconds." }

        Write-Host "`n========================================" -ForegroundColor Cyan
        Write-Host "             LAN SPEED TEST"
        Write-Host "========================================"
        Write-Host "Server:   $HostName"
        Write-Host "Duration: $Duration seconds per direction"
        Write-Host "Streams:  $Streams"
        Write-Host "`nChecking server and measuring latency..." -ForegroundColor Yellow

        $pings = [LanSpeedEngine]::Ping($HostName, $Port, 20)
        if ($pings.Length -eq 0) { throw "Could not communicate with server. Check its IP, port, and Windows Firewall." }
        $avgPing = ($pings | Measure-Object -Average).Average
        $minPing = ($pings | Measure-Object -Minimum).Minimum
        $maxPing = ($pings | Measure-Object -Maximum).Maximum
        $jitter = 0.0
        if ($pings.Length -gt 1) {
            $diffs = @()
            for ($i=1; $i -lt $pings.Length; $i++) { $diffs += [math]::Abs($pings[$i]-$pings[$i-1]) }
            $jitter = ($diffs | Measure-Object -Average).Average
        }

        Write-Host ("Latency:  {0:N2} ms avg | {1:N2} min | {2:N2} max" -f $avgPing,$minPing,$maxPing)
        Write-Host ("Jitter:   {0:N2} ms (mean consecutive variation)" -f $jitter)

        Write-Host "`nTesting upload (client -> server)..." -ForegroundColor Yellow
        $upBytes = [LanSpeedEngine]::TestDirection($HostName,$Port,$Duration,$Streams,$true)
        $upMbps = ($upBytes * 8.0) / ($Duration * 1000000.0)
        Write-Host ("Upload:   {0:N2} Mbps ({1:N2} MB/s)" -f $upMbps,($upMbps/8))

        Write-Host "`nTesting download (server -> client)..." -ForegroundColor Yellow
        $downBytes = [LanSpeedEngine]::TestDirection($HostName,$Port,$Duration,$Streams,$false)
        $downMbps = ($downBytes * 8.0) / ($Duration * 1000000.0)
        Write-Host ("Download: {0:N2} Mbps ({1:N2} MB/s)" -f $downMbps,($downMbps/8))

        Write-Host "`n----------------------------------------"
        Write-Host "TEST COMPLETED" -ForegroundColor Green
        Write-Host "----------------------------------------"
        Write-Host "`nActive network adapters:"
        Get-LinkInfo | Format-Table -AutoSize
        Save-Result "Upload" $upMbps $Duration $Streams $HostName
        Save-Result "Download" $downMbps $Duration $Streams $HostName
        if (-not $NoLog) { Write-Host "Results appended to: $PSScriptRoot\lan-speedtest-results.csv" }
    }
    default {
        Write-Host "LAN Speed Test - Windows 10"
        Write-Host ""
        Write-Host "Server: .\lan-speedtest.bat server"
        Write-Host "Client: .\lan-speedtest.bat client 192.168.1.100"
        Write-Host ""
        Write-Host "Options are available in the README."
    }
}
