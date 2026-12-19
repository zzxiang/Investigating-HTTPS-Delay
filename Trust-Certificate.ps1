# Trust the certificate that is bound to port 8443 on this machine, by copying its
# public part into the Trusted Root Certification Authorities store of the machine.
# Need to run PowerShell as Administrator
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script as an administrator."
}

# Find the certificate that the server really uses: the one bound to port 8443.
# The 40-hex-digit certificate hash is picked out of the netsh output by pattern,
# so this does not depend on the display language of Windows.
$bindingText = (netsh http show sslcert ipport=0.0.0.0:8443) -join "`n"
$match = [regex]::Match($bindingText, '(?<![0-9A-Fa-f])[0-9A-Fa-f]{40}(?![0-9A-Fa-f])')
if (-not $match.Success) {
    throw "No certificate is bound to port 8443. Run Bind-New-Certificate.ps1 first."
}
$thumbprint = $match.Value.ToUpper()

$personalPath = "Cert:\LocalMachine\My\$thumbprint"
if (-not (Test-Path -LiteralPath $personalPath)) {
    throw "The certificate $thumbprint bound to port 8443 was not found in Cert:\LocalMachine\My."
}
$cert = Get-Item -LiteralPath $personalPath

$rootPath = "Cert:\LocalMachine\Root\$thumbprint"
if (Test-Path -LiteralPath $rootPath) {
    Write-Host "Already trusted: $thumbprint ($($cert.Subject))"
    return
}

# Export only the public part (no private key) and import it as a trusted root.
$file = Join-Path $env:TEMP "$thumbprint.cer"
try {
    Export-Certificate -Cert $cert -FilePath $file | Out-Null
    Import-Certificate -FilePath $file -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
}
finally {
    Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue
}
Write-Host "Trusted the certificate $thumbprint ($($cert.Subject)) by adding it to Cert:\LocalMachine\Root"
