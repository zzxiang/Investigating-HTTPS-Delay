# Remove the certificate that Trust-Certificate.ps1 added to the Trusted Root Certification Authorities store.
# Need to run PowerShell as Administrator
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script as an administrator."
}

# Remove every certificate with this subject from the store, so repeated runs of
# Bind-New-Certificate.ps1 and Trust-Certificate.ps1 leave nothing behind.
$subject = "CN=Zhixiang.Investigating-HTTPS-Delay"
$certs = @(Get-ChildItem -Path Cert:\LocalMachine\Root | Where-Object { $_.Subject -eq $subject })
if ($certs.Count -eq 0) {
    Write-Host "No certificate with the subject $subject was found in Cert:\LocalMachine\Root."
    return
}
foreach ($cert in $certs) {
    Remove-Item -LiteralPath "Cert:\LocalMachine\Root\$($cert.Thumbprint)"
    Write-Host "Removed the certificate $($cert.Thumbprint) ($($cert.Subject)) from Cert:\LocalMachine\Root"
}
