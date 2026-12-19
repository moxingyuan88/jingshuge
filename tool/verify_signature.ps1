# Verify or sign a staged Windows binary before calculating distribution hashes.
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Path,
  [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{40}$')][string]$Thumbprint,
  [switch]$Sign
)
$ErrorActionPreference = 'Stop'
$target = Get-Item -LiteralPath $Path
if ($target.PSIsContainer -or $target.Extension -notin @('.dll', '.exe')) { throw 'Expected a staged EXE or DLL.' }
if ($Sign) {
  $certificate = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
    Where-Object { $_.Thumbprint -eq $Thumbprint -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) } |
    Select-Object -First 1
  if (!$certificate) { throw 'No matching valid code-signing certificate in CurrentUser\My.' }
  $null = Set-AuthenticodeSignature -LiteralPath $target.FullName -Certificate $certificate -HashAlgorithm SHA256 -TimestampServer 'http://timestamp.digicert.com'
}
$result = Get-AuthenticodeSignature -LiteralPath $target.FullName
if ($result.Status -ne 'Valid' -or $result.SignerCertificate.Thumbprint -ne $Thumbprint -or !$result.TimeStamperCertificate) {
  throw 'Signature, expected publisher or timestamp validation failed.'
}
