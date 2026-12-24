# Create the certificate
$cert = New-SelfSignedCertificate -DnsName "Zhixiang.Investigating-HTTPS-Delay"

# Export the certificate as a file
Export-Certificate -Cert $cert -FilePath "Zhixiang.Investigating-HTTPS-Delay.crt"

# Export the PFX for the server
$pwd = ConvertTo-SecureString -String "password123" -Force -AsPlainText
Export-PfxCertificate -Cert $cert -FilePath "Zhixiang.Investigating-HTTPS-Delay.pfx" -Password $pwd
