# Source: https://github.com/GMYXDS/adobe-fonts-transfer
[CmdletBinding()]
param(
    [switch]$NoSourceBanner
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if (-not $NoSourceBanner) {
    Write-Host 'Source: https://github.com/GMYXDS/adobe-fonts-transfer'
}

function Stop-WithError {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter(Mandatory = $true)]
        [int]$ExitCode
    )

    [Console]::Error.WriteLine("ERROR: $Message")
    exit $ExitCode
}

function Get-NodeText {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.XmlNode]$Parent,

        [Parameter(Mandatory = $true)]
        [string]$RelativeXPath
    )

    $node = $Parent.SelectSingleNode($RelativeXPath)
    if ($null -eq $node) {
        return ''
    }

    return $node.InnerText.Trim()
}

function ConvertTo-SafePathPart {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Fallback
    )

    $safeName = $Name.Trim()
    foreach ($invalidCharacter in [System.IO.Path]::GetInvalidFileNameChars()) {
        $safeName = $safeName.Replace([string]$invalidCharacter, '_')
    }

    # Windows does not allow a file or directory name to end in a dot or space.
    $safeName = $safeName.TrimEnd([char[]]@(' ', '.'))
    if ([string]::IsNullOrWhiteSpace($safeName)) {
        $safeName = $Fallback
    }

    # Protect against reserved Windows device names, with or without an extension.
    $baseName = $safeName.Split('.')[0]
    if ($baseName -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') {
        $safeName = "_$safeName"
    }

    return $safeName
}

$liveTypeRoot = Join-Path $env:APPDATA 'Adobe\CoreSync\plugins\livetype'
$entitlementsPath = Join-Path $liveTypeRoot 'c\entitlements.xml'
$encryptedDirectory = Join-Path $liveTypeRoot 'e'
$decryptedDirectory = Join-Path $liveTypeRoot 'r'
$outputDirectory = Join-Path (Get-Location).Path 'adobe_fonts_out'

if (-not (Test-Path -LiteralPath $entitlementsPath -PathType Leaf)) {
    Stop-WithError -Message "entitlements.xml was not found: $entitlementsPath" -ExitCode 1
}

try {
    $xmlDocument = New-Object System.Xml.XmlDocument
    $xmlDocument.PreserveWhitespace = $false
    $xmlDocument.Load($entitlementsPath)
} catch {
    Stop-WithError -Message "Failed to read entitlements.xml. The XML may be invalid. $($_.Exception.Message)" -ExitCode 2
}

$fontNodes = $xmlDocument.SelectNodes('/typekitSyncState/fonts/font')
if ($null -eq $fontNodes -or $fontNodes.Count -eq 0) {
    Stop-WithError -Message 'No font entries were found at /typekitSyncState/fonts/font.' -ExitCode 3
}

try {
    if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $outputDirectory -Force
    }
} catch {
    Stop-WithError -Message "Failed to create the output directory: $outputDirectory. $($_.Exception.Message)" -ExitCode 4
}

$exportedCount = 0
$missingEncryptedCount = 0
$missingDecryptedCount = 0
$failedCount = 0

Write-Host "Fonts in XML: $($fontNodes.Count)"
Write-Host "Output: $outputDirectory"

foreach ($fontNode in $fontNodes) {
    $id = Get-NodeText -Parent $fontNode -RelativeXPath './id'
    $fullName = Get-NodeText -Parent $fontNode -RelativeXPath './properties/fullName'
    $familyName = Get-NodeText -Parent $fontNode -RelativeXPath './properties/familyName'
    $displayName = if ([string]::IsNullOrWhiteSpace($fullName)) { "ID $id" } else { $fullName }

    # IDs are expected to be numeric. This also prevents a malformed ID from
    # escaping the Adobe cache directories through path traversal.
    if ($id -notmatch '^\d+$') {
        Write-Warning "[INVALID] A font entry has an invalid ID ('$id'): $displayName"
        $failedCount++
        continue
    }

    $encryptedPath = Join-Path $encryptedDirectory $id
    if (-not (Test-Path -LiteralPath $encryptedPath -PathType Leaf)) {
        Write-Host "[NOT FOUND] $displayName (ID: $id) is not in the encrypted cache."
        $missingEncryptedCount++
        continue
    }

    $decryptedPath = Join-Path $decryptedDirectory $id
    if (-not (Test-Path -LiteralPath $decryptedPath -PathType Leaf)) {
        Write-Host "[ENCRYPTED ONLY] $displayName (ID: $id) has no decrypted file; skipped."
        $missingDecryptedCount++
        continue
    }

    $safeFullName = ConvertTo-SafePathPart -Name $fullName -Fallback $id
    $fontOutputDirectory = $outputDirectory

    if (-not [string]::IsNullOrWhiteSpace($familyName)) {
        $safeFamilyName = ConvertTo-SafePathPart -Name $familyName -Fallback 'Unknown Family'
        $fontOutputDirectory = Join-Path $outputDirectory $safeFamilyName
    }

    $destinationPath = Join-Path $fontOutputDirectory "$safeFullName.otf"

    try {
        if (-not (Test-Path -LiteralPath $fontOutputDirectory -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $fontOutputDirectory -Force
        }

        Copy-Item -LiteralPath $decryptedPath -Destination $destinationPath -Force
        # Copy-Item can preserve the Hidden/System attributes from Adobe's cache.
        # The exported font should be a normal, visible file.
        (Get-Item -LiteralPath $destinationPath -Force).Attributes = [System.IO.FileAttributes]::Normal
        Write-Host "[EXPORTED] $displayName (ID: $id) -> $destinationPath"
        $exportedCount++
    } catch {
        Write-Warning "[FAILED] $displayName (ID: $id): $($_.Exception.Message)"
        $failedCount++
    }
}

Write-Host ''
Write-Host 'Finished.'
Write-Host "Exported: $exportedCount"
Write-Host "Missing from encrypted cache: $missingEncryptedCount"
Write-Host "Encrypted only (no decrypted file): $missingDecryptedCount"
Write-Host "Failed: $failedCount"

if ($failedCount -gt 0) {
    exit 5
}

exit 0
