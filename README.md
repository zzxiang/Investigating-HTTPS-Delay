# CAPI2 HTTPS Timeout

Try to reproduce an HTTPS timeout that may be caused by a quiet Windows behavior, and look for it in the CAPI2 event log.

> [!IMPORTANT]
> This demo does not behave the same way in every run. In my runs, the CAPI2 events did not always appear, and blocking outbound traffic did not always produce a timeout. Please read [Reproducibility and known limitations](#reproducibility-and-known-limitations) before you start.

## Overview

This repository tries to reproduce a puzzling problem: HTTPS requests from a Windows client to a server time out, even though the two programs are on the same LAN (or even the same machine) and a ping takes less than 1 ms.

In my runs, it showed two things:

1. **Certificate validation may make Windows go to the Internet.** When a client validates a server certificate, Windows may try to update its root certificates over the Internet. If outbound traffic is blocked, the HTTPS request may wait until that attempt times out. In some of my runs, the attempt appeared in the CAPI2 event log as Event ID 52 ("Retrieve Object from Network"), followed by Event ID 53. It did not appear in every run. After I turned on the Group Policy *Turn off Automatic Root Certificates Update*, the timeout no longer happened in this demo.
2. **The timeout you set is not always the timeout you get.** With a request timeout of 5 seconds, the .NET 10 client failed after about 5 seconds in my runs, but the .NET Framework 4.8 client failed after more than 10 seconds (11.3 seconds in the run shown in Step 7).

## Contents

### Projects

| Directory | Purpose |
| --- | --- |
| [Server/](Server/) | HTTPS server (.NET 10) listening on `https://localhost:8443/`. It prints the time at which each request arrives. |
| [Client/](Client/) | .NET 10 client. It sends one request with a 5-second timeout and prints how long it took. |
| [Client48/](Client48/) | .NET Framework 4.8 client. Same behavior as the .NET 10 client, and it also writes a verbose network trace to `network.log`. |

### Scripts

The **Admin** column says whether the script needs an elevated PowerShell (run as administrator):

| Script | Admin | Purpose |
| --- | --- | --- |
| [Bind-New-Certificate.ps1](Bind-New-Certificate.ps1) | Yes | Creates a self-signed certificate and binds it to port 8443 for the server |
| [Unbind-Certificate.ps1](Unbind-Certificate.ps1) | Yes | Removes the certificate binding from port 8443 |
| [Launch-Server.ps1](Launch-Server.ps1) | No | Starts the server |
| [Launch-Client.ps1](Launch-Client.ps1) | No | Runs the .NET 10 client |
| [Launch-Client48.ps1](Launch-Client48.ps1) | No | Runs the .NET Framework 4.8 client |
| [Add-Firewall-Rule.ps1](Add-Firewall-Rule.ps1) | Yes | Adds a firewall rule that blocks all outbound traffic |
| [Remove-Firewall-Rule.ps1](Remove-Firewall-Rule.ps1) | Yes | Removes that firewall rule |
| [Remove-Registry.ps1](Remove-Registry.ps1) | Yes | Deletes two registry values that hold the certificate auto-update state, to force a fresh network request during validation |
| [Generate-Certificate.ps1](Generate-Certificate.ps1) | Yes | Optional. Creates a self-signed certificate and exports it as a `.crt` and a `.pfx` file |
| [Verify-Certificate.ps1](Verify-Certificate.ps1) | Yes | Optional. Verifies the exported certificate with `certutil` and prints the related CAPI2 events, without using a client |
| [Trust-Certificate.ps1](Trust-Certificate.ps1) | Yes | Optional. Adds the certificate bound to port 8443 to the machine's Trusted Root Certification Authorities store (see [Ways to avoid the timeout](#ways-to-avoid-the-timeout)) |
| [Untrust-Certificate.ps1](Untrust-Certificate.ps1) | Yes | Optional. Removes that certificate from the Trusted Root Certification Authorities store again |

## Background

### The system

The original system is a client/server product deployed on-premises. The client runs on Windows and accesses the server over HTTPS. The server is a third-party product with a self-signed certificate. Outbound Internet access from the environment is restricted.

### The symptom

When the system was deployed to a new production environment, HTTPS requests from the client to the server often timed out, even though the two machines were on the same LAN and ping replies only took 1 ms.

### The suspected cause

When the client validates the server certificate, Windows may, depending on the cache state of the machine, try to access the Internet to update its root certificates. Outbound traffic to the Internet was blocked (possibly by a firewall), so that access may have waited until it timed out, and the HTTPS request to the server timed out as well.

This repository contains no data from the original environment. What it offers is the demo below, which shows a similar pattern on a test machine, but not in every run.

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
> These steps change your system. Step 1 binds a certificate to port 8443, Step 4 blocks all outbound traffic from the machine, and Step 5 deletes two registry values under `HKLM`. If you can, run them in a virtual machine, and clean up afterwards (Step 9).

Note that the results below are from my runs. They did not come out the same every time. See [Reproducibility and known limitations](#reproducibility-and-known-limitations).

### Step 1: Bind a self-signed certificate

Run [Bind-New-Certificate.ps1](Bind-New-Certificate.ps1) **as administrator**. It creates a self-signed certificate and binds it to port 8443, which is the port the server listens on.

### Step 2: Start the server

Run [Launch-Server.ps1](Launch-Server.ps1). The server prints:

```text
HTTPS Server running at https://localhost:8443/
Press Ctrl+C to stop.
```

### Step 3: Run a client in the normal case

On the same machine as the server, run a client. The two clients differ a little in how they behave on timeout, as described later.

- .NET 10: [Launch-Client.ps1](Launch-Client.ps1)
- .NET Framework 4.8: [Launch-Client48.ps1](Launch-Client48.ps1)

While Internet access is not blocked, the server prints a line for each request. This is the output from my runs (your timestamps and ports will differ):

```text
Server received request at 2026-11-28T11:27:26.3025425+09:00 [GET] from [::1]:51507
Server received request at 2026-11-28T11:28:21.1362930+09:00 [GET] from [::1]:49729
```

The client prints:

```text
Client sending request at 2026-11-28T11:27:26.1471380+09:00
Client received response at 2026-11-28T11:27:26.3156396+09:00
<html><body><h1>Hello from the Simple Server!</h1></body></html>
Client elapsed time: 170.15 ms
```

In this run, the client received the response right after the request was sent. This is the baseline.

### Step 4: Block outbound traffic

Run [Add-Firewall-Rule.ps1](Add-Firewall-Rule.ps1) **as administrator**. It adds a Windows firewall rule that blocks all outbound traffic from the machine.

To check the rule:

1. Press `Windows Key + R`, type `wf.msc`, and press **Enter** to open Windows Defender Firewall with Advanced Security.
2. Click **Outbound Rules** in the left-hand column.
3. Find the rule named "Zhixiang.CAPI2-HTTPS-Timeout".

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

### Step 7: Run the clients again

The two clients behaved differently in my runs.

The .NET 10 client timed out after 5 seconds, which matches the HTTP request timeout of 5 seconds in the client source code:

```powershell
PS > .\Launch-Client.ps1
Client sending request at 2026-11-28T22:17:06.6361344+09:00
Client received exception at 2026-11-28T22:17:11.6584373+09:00: TaskCanceledException: The request was canceled due to the configured HttpClient.Timeout of 5 seconds elapsing.
Client elapsed time: 5023.06 ms
```

The .NET Framework 4.8 client timed out after more than 10 seconds, even though the timeout is also set to 5 seconds in its source code:

```powershell
PS > .\Launch-Client48.ps1
Client sending request at 2026-11-28T22:18:07.9959329+09:00
Client received exception at 2026-11-28T22:18:19.3164587+09:00: TaskCanceledException: A task was canceled.
Client elapsed time: 11319.91 ms
```

These are the outputs of single runs. In other runs, blocking outbound traffic did not always produce a timeout, so a client may return normally here (see [Reproducibility and known limitations](#reproducibility-and-known-limitations)). In my runs, when this happened, waiting for a while and running the clients again brought the timeout back, and I sometimes had to repeat this several times. However, I do not know how long to wait.

### Step 8: Inspect the CAPI2 log

In Event Viewer, open the CAPI2 log and look for Event ID 52 ("Retrieve Object from Network") followed by Event ID 53, and later Event ID 20, which marks the completion of retrieving a third-party root certificate from the network. Not every request left such events; see [How to read a run](#how-to-read-a-run).

### Step 9: Clean up

1. Run [Remove-Firewall-Rule.ps1](Remove-Firewall-Rule.ps1) **as administrator**. A machine restart may be needed before Internet access fully recovers.
2. Run [Unbind-Certificate.ps1](Unbind-Certificate.ps1) **as administrator** to remove the certificate binding from port 8443. The certificate itself stays in the Windows certificate store; remove it manually if you want to: press `Windows Key + R`, run `certlm.msc`, and open `Personal → Certificates`, look for the entry issued to `Zhixiang.CAPI2-HTTPS-Timeout`.
3. If you ran [Trust-Certificate.ps1](Trust-Certificate.ps1), run [Untrust-Certificate.ps1](Untrust-Certificate.ps1) **as administrator** to remove the certificate from the Trusted Root Certification Authorities store.
4. If you no longer need the CAPI2 log, turn it off again:

   ```powershell
   wevtutil sl Microsoft-Windows-CAPI2/Operational /e:false
   ```

5. If you changed any Group Policy setting described below, set it back as well.
6. Step 5 deleted two registry values. None of the scripts in this repository restores them.

## Optional: trigger the events without a client

You may also be able to trigger a similar network retrieval without running a client, by verifying a certificate with `certutil`.

1. Run [Generate-Certificate.ps1](Generate-Certificate.ps1). It creates a self-signed certificate and exports it as `Zhixiang.CAPI2-HTTPS-Timeout.crt` and `Zhixiang.CAPI2-HTTPS-Timeout.pfx`.
2. With Steps 4 and 5 applied, run [Verify-Certificate.ps1](Verify-Certificate.ps1) **as administrator**. The script turns on the CAPI2 log, verifies the `.crt` file with `certutil -verify`, and then prints the events with ID 20, 52 and 53 recorded in the last 20 seconds. Event ID 20 marks the completion of retrieving a third-party root certificate from the network. If no such event was recorded, the script says so. When the script ends, it restores the log to its previous setting, so Step 6 is not needed for it.
3. In my runs, I sometimes had to wait and run step 2 again to make the timeout and the events show up again. However, I do not know how long to wait.

> [!NOTE]
> The exported `.pfx` file uses the fixed password `password123`. It is for demo purposes only. Delete the exported files when you are done.

## Reproducibility and known limitations

This demo does not behave the same way in every run. The two points below are observations from my own runs. They are not conclusions. I do not know the causes, I have not found a way to make the timeout happen every time, and I have not investigated them further.

1. **CAPI2 events may not appear.** In some runs, an HTTPS request left no Event ID 52 or 53 in the CAPI2 log.
2. **Blocking outbound traffic does not always produce a timeout.** In my runs, after a timeout had happened once, Windows seemed not to time out again for a period of time. Restarting the machine did not change this. I do not know why, and I do not know how long this period lasts.

### How to read a run

What I can rely on is what a given run showed. What I could not rely on is that the next run shows the same. So I read each run like this:

1. **The elapsed time printed by the client is what I go by.** The client prints it in every run (see Step 7). I count a run as showing the timeout only if the client timed out, or took clearly longer than the baseline from Step 3.
2. **The CAPI2 events are supporting evidence.** When Event ID 52 and 53 appear, they show that Windows tried to retrieve an object from the network. When they do not appear, I do not know why, so I do not take their absence to mean that Windows did not try.
3. **The outputs in this README are single runs.** Please treat them as examples of what a run looked like, not as results that every run will give.

If you do not see the behavior, a few things are worth confirming first. These are only the preconditions of the steps above, not a fix for the two observations:

- Step 3 works as the baseline: the client gets a response quickly while outbound traffic is not blocked.
- The firewall rule from Step 4 exists, and a request to a public website such as `ping github.com` fails.
- The CAPI2 log is turned on (Step 6) before you run the clients in Step 7.

## Understand the results

| Client | Configured timeout | Elapsed time in the run shown in Step 7 |
| --- | --- | --- |
| .NET 10 | 5 s | 5,023.06 ms |
| .NET Framework 4.8 | 5 s | 11,319.91 ms |

In the runs where the timeout happened, both clients were affected under the same conditions: outbound traffic blocked and the registry values from Step 5 removed. A likely explanation is that the HTTPS request cannot finish while Windows waits for the certificate retrieval to time out. The Group Policy described below made the timeout go away in this demo, which fits that explanation. The two clients differed in when they gave up.

Both clients accept any server certificate: the certificate validation callback in each of them always returns `true`. So the delay does not come from a certificate rejected by the callback. It suggests that the wait happens while Windows builds the certificate chain, before the callback is able to decide anything.

The .NET Framework 4.8 client enables verbose network tracing (see [App.config](Client48/App.config)) and writes it to `network.log` in the same directory as `Client48.exe`, which may help show where the time goes.

I have not found official documentation that explains why the application-level timeout is not honored on .NET Framework 4.8 here. One plausible explanation, which is a hypothesis and has not been verified, is that building the certificate chain is a synchronous native call that the timeout cannot interrupt, so the timeout can only take effect after the call returns. A [discussion in the .NET runtime repository](https://github.com/dotnet/runtime/issues/35839) describes a similar limitation for .NET Core: building a certificate chain cannot be canceled with a cancellation token.

## Ways to avoid the timeout

Below are three ways to avoid the timeout in this demo. Try them one at a time, and undo each one (see Step 9) before you try the next. Otherwise you cannot tell which one made the difference.

### Trust the server certificate on the client machine

**Status: not tested yet.** The two scripts for this method have not been run at the time of writing, so I do not know whether this method avoids the timeout in this demo.

The idea is to add the server's certificate to the Trusted Root Certification Authorities store of the client machine, so that Windows already trusts it when the client validates the server certificate. This is the usual way to deal with a self-signed server certificate. It adds only this one certificate to the store, and it does not change how Windows handles any other certificate, unlike the two Group Policy settings below. It only affects programs on this machine that connect to a server presenting this certificate. In this demo, the server and the client run on the same machine, so this is also the client machine.

How I plan to try it:

1. Follow Steps 1 to 7 and confirm that the clients time out. If they do not, wait and try again (see [Reproducibility and known limitations](#reproducibility-and-known-limitations)).
2. Run [Trust-Certificate.ps1](Trust-Certificate.ps1) **as administrator**. It finds the certificate that is bound to port 8443 (the one the server really uses), exports only its public part, and imports it into `Cert:\LocalMachine\Root`.
3. Run the clients again, and look at the CAPI2 log as in Step 8.
4. To undo it, run [Untrust-Certificate.ps1](Untrust-Certificate.ps1) **as administrator**.

Keep in mind that a quick response after running Trust-Certificate.ps1 does not prove that this method worked, because it can also be the period in which Windows does not time out, as described in [Reproducibility and known limitations](#reproducibility-and-known-limitations). Please read the result as described in [How to read a run](#how-to-read-a-run).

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

Set the policy *Turn off Automatic Root Certificates Update* to **Enabled**. In my runs of this demo, the timeout no longer happened with this policy enabled. This policy turns off the automatic root certificate update mechanism only. I did not test its effect on any other kind of network retrieval during chain building.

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

Below is the output of a single run of the .NET 10 client on my machine with the value set to 3.

```plain
Client sending request at 2026-12-13T17:14:06.7882835+09:00
Client received response at 2026-12-13T17:14:09.9123228+09:00
<html><body><h1>Hello from the Simple Server!</h1></body></html>
Client elapsed time: 3125.52 ms
```

Below is the output of a single run of the .NET Framework 4.8 client.

```plain
Client sending request at 2026-12-13T17:14:33.6739338+09:00
Client received response at 2026-12-13T17:14:36.7573639+09:00
<html><body><h1>Hello from the Simple Server!</h1></body></html>
Client elapsed time: 3080.32 ms
```

Again, note that the 3-second response may not reproduce every time. Once the 3-second response happens, the following runs may receive responses immediately for a while.

Also notice that there is an *Allow issuer certificate (AIA) retrieval* option in the *Network Retrieval* panel. It is to control whether to download missing intermediate certificates during certificate validation. This is a different mechanism from the automatic root certificate update shown in this repository.

## Tracing

- **CAPI2 log:** the CAPI2 event log in Event Viewer may record the certificate retrieval attempts (see Step 6 and Step 8).
- **`network.log`:** the .NET Framework 4.8 client writes a verbose network trace to this file, next to `Client48.exe`.

## References

- [SslStream should support cancelling certificate chain building (dotnet/runtime #35839)](https://github.com/dotnet/runtime/issues/35839)
- [Manage Network Retrieval and Path Validation (Microsoft)](https://technet.microsoft.com/en-us/library/cc771429)
