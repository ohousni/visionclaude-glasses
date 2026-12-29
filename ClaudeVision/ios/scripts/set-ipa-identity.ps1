<#
.SYNOPSIS
  Writes your Apple Team ID (and optionally a bundle ID) into an unsigned VisionClaude IPA.

.DESCRIPTION
  Meta's glasses SDK reads MWDAT > TeamID from the app's Info.plist. A Mac build fills it in;
  an IPA built on GitHub without IOS_DEVELOPMENT_TEAM has it blank. Run this BEFORE signing:
  changing a signed app breaks its signature, so signed IPAs are refused.
  The original file is left alone. Works in Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
  .\set-ipa-identity.ps1 -Ipa .\VisionClaude-unsigned-arm64.ipa -TeamId ABCDE12345 -BundleId com.yourname.visionclaude

.EXAMPLE
  .\set-ipa-identity.ps1 -ShowTeamId .\some-app-you-signed.ipa
  Prints the Team ID found in an IPA that is already signed with your Apple ID.
#>
[CmdletBinding(DefaultParameterSetName = 'Set')]
param(
  [Parameter(Mandatory, ParameterSetName = 'Set')] [string] $Ipa,
  [Parameter(Mandatory, ParameterSetName = 'Set')] [string] $TeamId,
  [Parameter(ParameterSetName = 'Set')] [string] $BundleId,
  [Parameter(ParameterSetName = 'Set')] [string] $OutFile,
  [Parameter(Mandatory, ParameterSetName = 'Show')] [string] $ShowTeamId
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

if ($ShowTeamId) {
  $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $ShowTeamId).ProviderPath)
  try {
    $entry = $zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/embedded\.mobileprovision$' } | Select-Object -First 1
    if (-not $entry) { throw 'This IPA has no provisioning profile, so it is not signed yet.' }
    $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::ASCII)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
  } finally { $zip.Dispose() }
  if ($text -notmatch '<key>TeamIdentifier</key>\s*<array>\s*<string>([A-Z0-9]{10})</string>') { throw 'No Team ID in the profile.' }
  return $Matches[1]
}

if ($TeamId -cnotmatch '^[A-Z0-9]{10}$') { throw 'TeamId must be 10 capital letters/digits.' }
if ($BundleId -and $BundleId -notmatch '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$') { throw 'BundleId must look like com.yourname.visionclaude.' }

$source = (Resolve-Path -LiteralPath $Ipa).ProviderPath
if (-not $OutFile) {
  $OutFile = Join-Path (Split-Path $source) ([IO.Path]::GetFileNameWithoutExtension($source) + "-$TeamId.ipa")
}
$target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
if ($target -eq $source) { throw 'OutFile must be different from Ipa.' }

function Get-PlistValue($dict, [string] $key) {
  $k = $dict.SelectSingleNode("key[text()='$key']")
  if (-not $k) { throw "Info.plist has no '$key' entry." }
  $k.SelectSingleNode('following-sibling::*[1]')
}

Copy-Item -LiteralPath $source -Destination $target -Force
$done = $false
try {
  $zip = [IO.Compression.ZipFile]::Open($target, 'Update')
  try {
    if ($zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/(embedded\.mobileprovision|_CodeSignature/)' }) {
      throw 'This IPA is already signed. Use the unsigned one.'
    }
    $entry = $zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/Info\.plist$' } | Select-Object -First 1
    if (-not $entry) { throw 'No Payload/*.app/Info.plist in this file. Is it an IPA (not the .zip GitHub wraps it in)?' }

    $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::UTF8)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if ($text.StartsWith('bplist')) { throw 'Info.plist is in binary form. Use an IPA from the iOS build workflow.' }

    $xml = New-Object Xml.XmlDocument
    $xml.PreserveWhitespace = $true
    $xml.XmlResolver = $null   # don't fetch Apple's DTD
    $xml.LoadXml($text)
    $root = $xml.SelectSingleNode('/plist/dict')
    (Get-PlistValue (Get-PlistValue $root 'MWDAT') 'TeamID').InnerText = $TeamId
    if ($BundleId) { (Get-PlistValue $root 'CFBundleIdentifier').InnerText = $BundleId }
    $finalId = (Get-PlistValue $root 'CFBundleIdentifier').InnerText

    # .NET writes an empty internal subset ("[]") that Apple's plist parser rejects.
    $out = $xml.OuterXml -replace '(<!DOCTYPE plist [^>\[]*)\[\]>', '$1>'
    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($out)
    $stream = $entry.Open()
    try { $stream.SetLength(0); $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
  } finally { $zip.Dispose() }
  $done = $true
} finally {
  if (-not $done) { Remove-Item -LiteralPath $target -Force }
}

Write-Host "Wrote $target"
Write-Host "  Team ID:   $TeamId"
Write-Host "  Bundle ID: $finalId"
Write-Host 'Still unsigned. Sign it with the Apple ID that owns this team, and keep this exact bundle ID.'
