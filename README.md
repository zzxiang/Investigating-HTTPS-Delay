# Investigating HTTPS Delay

Try to reproduce an HTTPS delay (timeout) that is caused by a quiet Windows behavior, and look for it in the CAPI2 event log.

## Overview

This repository attempts to reproduce and investigate a puzzling problem: HTTPS requests from a Windows client to a server take more than 10 seconds (or even time out), despite both programs running on the same LAN or on the same machine,and ping times of less than 1 ms.

It showed two things:

1. **Certificate validation may make Windows go to the Internet.** When a client validates a server certificate, Windows may try to update its root certificates over the Internet. If outbound traffic is blocked, the HTTPS request may wait until that attempt ends. In my run of the clients with a 20-second timeout, the response came back after about 11 seconds, and the CAPI2 event log recorded Event ID 52 ("Retrieve Object from Network"), Event ID 53 and Event ID 20 at that time. After I turned on the Group Policy *Turn off Automatic Root Certificates Update*, the delay no longer happened in this demo.
2. **In old .NET Framework, the timeout you set is not always the timeout you get.** The wait was about 11 seconds for both the .NET 10 client and the .NET Framework 4.8 client with a 20-second timeout. With a request timeout of 5 seconds, the .NET 10 client failed after about 5 seconds, but the .NET Framework 4.8 client failed only after the wait was over, after more than 10 seconds.

Note that the delay did not show up in every run. See Step 7 below.

## Contents

### Projects

| Directory | Purpose |
| --- | --- |
| [Server/](Server/) | HTTPS server (.NET 10) listening on `https://localhost:8443/`. It prints the time at which each request arrives. |
| [Client/](Client/) | .NET 10 client. It sends one request and prints how long it took. The timeout is an optional argument in seconds, and the default is 20. |
| [Client48/](Client48/) | .NET Framework 4.8 client. Same behavior as the .NET 10 client, and it also writes a verbose network trace to `network.log`. |

### Scripts

The **Admin** column says whether the script needs an elevated PowerShell (run as administrator):

| Script | Admin | Purpose |
| --- | --- | --- |
| [Bind-New-Certificate.ps1](Bind-New-Certificate.ps1) | Yes | Creates a self-signed certificate and binds it to port 8443 for the server |
| [Unbind-Certificate.ps1](Unbind-Certificate.ps1) | Yes | Removes the certificate binding from port 8443 |
| [Launch-Server.ps1](Launch-Server.ps1) | No | Starts the server |
| [Launch-Client.ps1](Launch-Client.ps1) | No | Runs the .NET 10 client. Takes an optional `-TimeoutSeconds` (default 20) |
| [Launch-Client48.ps1](Launch-Client48.ps1) | No | Runs the .NET Framework 4.8 client. Takes an optional `-TimeoutSeconds` (default 20) |
| [Add-Firewall-Rule.ps1](Add-Firewall-Rule.ps1) | Yes | Adds a firewall rule that blocks all outbound traffic |
| [Remove-Firewall-Rule.ps1](Remove-Firewall-Rule.ps1) | Yes | Removes that firewall rule |
| [Remove-Registry.ps1](Remove-Registry.ps1) | Yes | Deletes two registry values that hold the certificate auto-update state, to force a fresh network request during validation |
| [Generate-Certificate.ps1](Generate-Certificate.ps1) | Yes | Optional. Creates a self-signed certificate and exports it as a `.crt` and a `.pfx` file |
| [Verify-Certificate.ps1](Verify-Certificate.ps1) | Yes | Optional. Verifies the exported certificate with `certutil` and prints the related CAPI2 events, without using a client |
| [Trust-Certificate.ps1](Trust-Certificate.ps1) | Yes | Optional. Adds the certificate bound to port 8443 to the machine's Trusted Root Certification Authorities store (see [Ways to avoid the timeout](#ways-to-avoid-the-timeout)) |
| [Untrust-Certificate.ps1](Untrust-Certificate.ps1) | Yes | Optional. Removes that certificate from the Trusted Root Certification Authorities store again |

## Background

### The system

The puzzling problem mentioned in [Overview](#overview) comes from a system I dealt with at work. The original system is a client/server product deployed on-premises. The client runs on Windows and accesses the server over HTTPS. The server is a third-party product with a self-signed certificate. Outbound Internet access from the environment is restricted.

### The symptom

When the system was deployed to a new production environment, HTTPS requests from the client to the server often timed out, even though the two machines were on the same LAN and ping replies only took 1 ms.

### The suspected cause

When the client validates the server certificate, Windows may, depending on the cache state of the machine, try to access the Internet to update its root certificates. Outbound traffic to the Internet was blocked (possibly by a firewall), so that access may have waited until it timed out, and the HTTPS request to the server timed out as well.

This repository contains no data from the original environment. What it offers is the demo below, which shows a similar pattern on a test machine.

## Environment

This repository was tested with:

- Windows 11 Pro 26H2
- PowerShell 5.1
- .NET 10.0, except [Client48](Client48/), which targets .NET Framework 4.8

The launch scripts call `dotnet run`, so you need the .NET SDK to build and run the projects.

Check the Windows version:

```powershell
Get-ComputerInfo | Select-Object OsName, OSDisplayVersion, OsHardwareAbstractionLayer
```

Check the PowerShell version:

```powershell
$PSVersionTable
```

Check the .NET version:

```powershell
dotnet --version
```

## Reproduce the behavior

> [!WARNING]
> These steps change your system. Step 1 binds a certificate to port 8443, Step 4 blocks all outbound traffic from the machine, and Step 5 deletes two registry values under `HKLM`. If you can, run them in a virtual machine, and clean up afterwards (Step 10).

### Step 1: Bind a self-signed certificate

Run [Bind-New-Certificate.ps1](Bind-New-Certificate.ps1) **as administrator**. It creates a self-signed certificate and binds it to port 8443, which is the port the server listens on.

### Step 2: Start the server

Run [Launch-Server.ps1](Launch-Server.ps1). The server prints:

```text
HTTPS Server running at https://localhost:8443/
Press Ctrl+C to stop.
```

### Step 3: Run the clients in the normal case

On the same machine as the server, run the clients. The two clients differ a little in how they behave on timeout, as described later. They use a 20-second timeout unless you pass another one (see Step 7).

- .NET 10: [Launch-Client.ps1](Launch-Client.ps1)
- .NET Framework 4.8: [Launch-Client48.ps1](Launch-Client48.ps1)

While Internet access is not blocked, the server prints a line for each request. This is the output from my runs (your timestamps and ports will differ):

```text
Server received request at 2026-12-26T10:17:41.8880372+09:00 [GET] from [::1]:65324
```

The clients prints:

```text
Client sending request at 2026-12-26T10:17:41.7109715+09:00
Client received response at 2026-12-26T10:17:41.9036342+09:00
<html><body><h1>Hello from the Simple Server!</h1></body></html>
Client timeout: 20.00 s; elapsed time: 194.69 ms
```

In this run, the client received the response right after the request was sent. This is the baseline.

### Step 4: Block outbound traffic

>[!NOTE]
>This step assumes that the built-in Windows Defender Firewall manages outbound traffic. If you use other security software instead, use it to block outbound traffic.

Run [Add-Firewall-Rule.ps1](Add-Firewall-Rule.ps1) **as administrator**. It adds a Windows firewall rule that blocks all outbound traffic from the machine.

To check the rule:

1. Press `Windows Key + R`, type `wf.msc`, and press **Enter** to open Windows Defender Firewall with Advanced Security.
2. Click **Outbound Rules** in the left-hand column.
3. Find the rule named "Zhixiang.Investigating-HTTPS-Delay".

Then try to reach any website, for example `ping github.com`, to confirm that Internet access is blocked.

### Step 5: Clear the certificate cache state

Run [Remove-Registry.ps1](Remove-Registry.ps1) **as administrator**. In my run, it printed:

```text
Removed registry value: HKLM:\SOFTWARE\Microsoft\SystemCertificates\AuthRoot\AutoUpdate\EncodedCtl
Removed registry value: HKLM:\SOFTWARE\Microsoft\SystemCertificates\AuthRoot\AutoUpdate\LastSyncTime
```

The script prints a line only for a value that exists, so it prints nothing for a value that is already absent.

### Step 6: Turn on the CAPI2 log

Turn on the CAPI2 event log. It is off by default. In Event Viewer, open *Applications and Services Logs → Microsoft → Windows → CAPI2 → Operational*, right-click it and choose **Enable Log**.

Alternatively, run this command as administrator:

```powershell
wevtutil sl Microsoft-Windows-CAPI2/Operational /e:true
```

### Step 7: Run a client again

Either the .NET 10 client or the .NET Framework 4.8 client is fine. This time, the response will be delayed for more than 10 seconds. The following run shows a delay of about 11.26 seconds.

```plain
Client sending request at 2026-12-26T13:01:56.7128437+09:00
Client received response at 2026-12-26T13:02:07.9725811+09:00
<html><body><h1>Hello from the Simple Server!</h1></body></html>
Client timeout: 20.00 s; elapsed time: 11261.26 ms
```

> [!NOTE]
> Not every run shows the delay. After a delay had happened once, the next run may get the response immediately like the normal case (Step 3). When this happened, waiting for a while and running the clients again may the delay back. Restarting the computer might also help.

### Step 8: Inspect the CAPI2 log

In Event Viewer, open the CAPI2 log and compare the time of the events with the times printed by the client in Step 7. Look for Event ID 52 ("Retrieve Object from Network") followed by Event ID 53, and later Event ID 20, which marks the completion of retrieving a third-party root certificate from the network.

### Step 9: Run the clients with a 5-second timeout

Now set the timeout to 5 seconds and look at how the two clients differ.

Run `.\Launch-Client.ps1 -TimeoutSeconds 5` for the .NET 10 client. It will time out after 5 seconds, which matches the timeout argument set.

```plain
Client sending request at 2026-12-26T13:51:25.6077634+09:00
Client received exception at 2026-12-26T13:51:30.6553156+09:00: TaskCanceledException: The request was canceled due to the configured HttpClient.Timeout of 5 seconds elapsing.
Client timeout: 5.00 s; elapsed time: 5048.27 ms
```

**CAPI2 events do not appear in this case.** In a run where the .NET 10 client timed out after 5 seconds, the CAPI2 log showed no Event ID 52 or 53 for the request, and the unfiltered log showed no CAPI2 events around the request either. In the 20-second run in Step 8, the events appeared when the response was returned. A possible explanation is that the events are written only when the retrieval completes, and the client had already given up and exited after 5 seconds. This is a hypothesis. I did not test it further, for example by keeping the client process alive after the timeout and checking whether the events show up later. So I do not take the absence of the events to mean that Windows did not try to retrieve anything.

Wait for a while and run `.\Launch-Client48.ps1 -TimeoutSeconds 5` for the .NET Framework 4.8 client. It timed out after more than 10 seconds, even though the timeout is also 5 seconds:

```plain
Client sending request at 2026-12-26T14:07:58.7682530+09:00
Client received exception at 2026-12-26T14:08:10.9078950+09:00: TaskCanceledException: A task was canceled.
Client timeout: 5.00 s; elapsed time: 12138.65 ms
```

 See [Understand the results](#understand-the-results).

### Step 10: Clean up

1. Run [Remove-Firewall-Rule.ps1](Remove-Firewall-Rule.ps1) **as administrator**. A machine restart may be needed before Internet access fully recovers.
2. Run [Unbind-Certificate.ps1](Unbind-Certificate.ps1) **as administrator** to remove the certificate binding from port 8443. The certificate itself stays in the Windows certificate store; remove it manually if you want to: press `Windows Key + R`, run `certlm.msc`, and open `Personal → Certificates`, look for the entry issued to `Zhixiang.Investigating-HTTPS-Delay`.
3. If you ran [Trust-Certificate.ps1](Trust-Certificate.ps1) described below, run [Untrust-Certificate.ps1](Untrust-Certificate.ps1) **as administrator** to remove the certificate from the Trusted Root Certification Authorities store.
4. If you no longer need the CAPI2 log, turn it off again:

   ```powershell
   wevtutil sl Microsoft-Windows-CAPI2/Operational /e:false
   ```

5. If you changed any Group Policy setting described below, set it back as well.
6. Step 5 deleted two registry values. None of the scripts in this repository restores them.

## Optional: trigger the events without a client

You may also be able to trigger a similar network retrieval without running a client, by verifying a certificate with `certutil`.

1. Run [Generate-Certificate.ps1](Generate-Certificate.ps1). It creates a self-signed certificate and exports it as `Zhixiang.Investigating-HTTPS-Delay.crt` and `Zhixiang.Investigating-HTTPS-Delay.pfx`.
2. With Steps 4 and 5 applied, run [Verify-Certificate.ps1](Verify-Certificate.ps1) **as administrator**. The script turns on the CAPI2 log, verifies the `.crt` file with `certutil -verify`, and then prints the events with ID 20, 52 and 53 recorded in the last 20 seconds. Event ID 20 marks the completion of retrieving a third-party root certificate from the network. If no such event was recorded, the script says so. When the script ends, it restores the log to its previous setting, so Step 6 is not needed for it.

> [!NOTE]
> The exported `.pfx` file uses the fixed password `password123`. It is for demo purposes only. Delete the exported files when you are done.

## About the results

| Client | Configured timeout | Outcome | Elapsed time |
| --- | --- | --- | --- |
| .NET 10 | 20 s | Response received | about 11 s |
| .NET Framework 4.8 | 20 s | Response received | about 11 s |
| .NET 10 | 5 s | Timed out | about 5 s |
| .NET Framework 4.8 | 5 s | Timed out | about 12 s |

**Why the 5-second timeout does not stop the .NET Framework 4.8 client:** The 4.8 runs show that the client was blocked for about 12 seconds, whatever the timeout was. With a 20-second timeout it received the response after about 12 seconds, and with a 5-second timeout it failed only after about 12 seconds, when the wait was over. So the application-level timeout took effect only after the blocking wait returned. The .NET 10 client, in contrast, gave up after 5 seconds. It is possible that in the old .NET Framework, the behavior of building the certificate chain is implemented with a synchronous native call, so that an application-level timeout cannot interrupt it. I have not found official documentation that describes it for .NET Framework 4.8. A [discussion in the .NET runtime repository](https://github.com/dotnet/runtime/issues/35839) describes a similar limitation for .NET Core: building a certificate chain cannot be canceled with a cancellation token.

## Ways to avoid the timeout

Below are three ways to avoid the timeout in this demo. Try them one at a time, and undo each one (see Step 10) before you try the next. Otherwise you cannot tell which one made the difference.

### Trust the server certificate on the client machine

The idea is to add the server's certificate to the Trusted Root Certification Authorities store of the client machine, so that Windows already trusts it when the client validates the server certificate. This is the usual way to deal with a self-signed server certificate. It adds only this one certificate to the store, and it does not change how Windows handles any other certificate, unlike the two Group Policy settings below. It only affects programs on this machine that connect to a server presenting this certificate.

Here's how to try it:

1. Keep the clients not running for a long time, to ensure that Windows does not remember the certification result.
2. Follow Steps 1 to 6, except step 3.
3. Run [Trust-Certificate.ps1](Trust-Certificate.ps1) **as administrator**. It finds the certificate that is bound to port 8443 (the one the server really uses), exports only its public part, and imports it into `Cert:\LocalMachine\Root`.
4. Run the clients to see that whether the responses return without delay.
5. To undo it, run [Untrust-Certificate.ps1](Untrust-Certificate.ps1) **as administrator**.

> [!CAUTION]
> A certificate in the Trusted Root Certification Authorities store is trusted by every program on the machine that uses this store. Only trust a certificate that you have verified to be your server's, for example by comparing its thumbprint, and remove it when you no longer need it. On a real client machine, import only the server's public certificate file, never its private key (the `.pfx` file).

The other two ways use **Group Policy**, which can configure how Windows retrieves certificates.

### Turn off automatic root certificate updates

Find this Group Policy path:

```text
Computer Configuration →
Administrative Templates →
System →
Internet Communication Management →
Internet Communication Settings
```

Set the policy *Turn off Automatic Root Certificates Update* to **Enabled** and run the clients again to see the HTTPS response return without delay.

> [!CAUTION]
> This changes the certificate behavior of the whole machine: the machine no longer refreshes its root certificates through this mechanism. Evaluate the security implications before using it outside a test machine.

### Change network retrieval settings

Find this Group Policy path:

```text
Computer Configuration →
Windows Settings →
Security Settings →
Public Key Policies →
Certificate Path Validation Settings →
Network Retrieval
```

Check **Define these policy settings**, and then set **Default URL retrieval timeout (in seconds)** to a shorter value. This is the timeout for network retrieval during path validation. See [Manage Network Retrieval and Path Validation](https://technet.microsoft.com/en-us/library/cc771429). For example, if you set the value to 3, then both the .NET 10 client and the .NET Framework 4.8 client will receive responses within about 3 seconds.

Again, note that the 3-second response may not reproduce every time. Once the 3-second response happens, the following runs may receive responses immediately for a while (see Step 7).

Also notice that there is an *Allow issuer certificate (AIA) retrieval* option in the *Network Retrieval* panel. It is to control whether to download missing intermediate certificates during certificate validation. This is a different mechanism from the automatic root certificate update shown in this repository.

## Tracing

- **CAPI2 log:** the CAPI2 event log in Event Viewer may record the certificate retrieval attempts (see Step 6 and Step 8).
- **`network.log`:** the .NET Framework 4.8 client writes a verbose network trace to this file, next to `Client48.exe`.

## References

- [SslStream should support cancelling certificate chain building (dotnet/runtime #35839)](https://github.com/dotnet/runtime/issues/35839)
- [Manage Network Retrieval and Path Validation (Microsoft)](https://technet.microsoft.com/en-us/library/cc771429)
