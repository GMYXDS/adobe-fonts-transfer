# Source: https://github.com/GMYXDS/adobe-fonts-transfer
[CmdletBinding()]
param(
    [switch]$NoPause
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$sourceLine = 'Source: https://github.com/GMYXDS/adobe-fonts-transfer'
$script:LogPath = $null
$script:LogFileName = 'adobe_fonts_transfer_result.txt'

function Wait-BeforeExit {
    if ($NoPause) {
        return
    }

    Write-Host ''
    Write-Host 'Press any key to close this window...'
    try {
        if (-not [Console]::IsInputRedirected) {
            $null = [Console]::ReadKey($true)
        } else {
            $null = Read-Host
        }
    } catch {
        # Some non-interactive hosts do not expose a console. In that case,
        # there is nothing useful to wait for.
    }
}

function Write-Log {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Message,

        [ValidateSet('Normal', 'Warning', 'Error')]
        [string]$Level = 'Normal'
    )

    switch ($Level) {
        'Warning' { Write-Host $Message -ForegroundColor Yellow }
        'Error'   { Write-Host $Message -ForegroundColor Red }
        default   { Write-Host $Message }
    }

    if (-not [string]::IsNullOrWhiteSpace($script:LogPath)) {
        Add-Content -LiteralPath $script:LogPath -Value $Message -Encoding UTF8
    }
}

function Write-FontResult {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Status,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Id,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath,

        [ValidateSet('Normal', 'Warning', 'Error')]
        [string]$Level = 'Normal'
    )

    # ENCRYPTED ONLY is the longest status (14 characters). Pad every other
    # status to the same width so IDs and paths line up in the console and log.
    $statusColumn = '[{0,-14}]' -f $Status
    Write-Log "$statusColumn $Id -> $RelativePath" -Level $Level
}

function Complete-Script {
    param(
        [Parameter(Mandatory = $true)]
        [int]$ExitCode
    )

    if (-not [string]::IsNullOrWhiteSpace($script:LogPath)) {
        Write-Log "Result log: $script:LogFileName"
    }
    Wait-BeforeExit
    exit $ExitCode
}

function Stop-WithError {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter(Mandatory = $true)]
        [int]$ExitCode
    )

    Write-Log "ERROR: $Message" -Level Error
    Complete-Script -ExitCode $ExitCode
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

function Get-PreferredLocaleNode {
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.XmlNode]$FontNode
    )

    $localeNodes = $FontNode.SelectNodes('./properties/i18n/locales/locale')
    if ($null -eq $localeNodes -or $localeNodes.Count -eq 0) {
        return $null
    }

    # ianaTag may be any language. Adobe places the preferred localized name
    # first, so use the first locale without applying a language preference.
    return $localeNodes.Item(0)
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

$outputDirectory = Join-Path (Get-Location).Path 'adobe_fonts_out'
Write-Host $sourceLine

try {
    if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $outputDirectory -Force
    }
} catch {
    Write-Host "ERROR: Failed to create the output directory: $outputDirectory. $($_.Exception.Message)" -ForegroundColor Red
    Wait-BeforeExit
    exit 4
}

$script:LogPath = Join-Path $outputDirectory $script:LogFileName
try {
    Set-Content -LiteralPath $script:LogPath -Value $sourceLine -Encoding UTF8 -Force
    (Get-Item -LiteralPath $script:LogPath -Force).Attributes = [System.IO.FileAttributes]::Normal
} catch {
    $script:LogPath = $null
    Write-Host "ERROR: Failed to create the result log in: $outputDirectory. $($_.Exception.Message)" -ForegroundColor Red
    Wait-BeforeExit
    exit 6
}

$liveTypeRoot = Join-Path $env:APPDATA 'Adobe\CoreSync\plugins\livetype'
$entitlementsPath = Join-Path $liveTypeRoot 'c\entitlements.xml'
$encryptedDirectory = Join-Path $liveTypeRoot 'e'
$decryptedDirectory = Join-Path $liveTypeRoot 'r'

Write-Log "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Log "Input: $entitlementsPath"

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

$exportedCount = 0
$missingEncryptedCount = 0
$missingDecryptedCount = 0
$failedCount = 0

Write-Log "Fonts in XML: $($fontNodes.Count)"
Write-Log 'Output: .\adobe_fonts_out'

foreach ($fontNode in $fontNodes) {
    $id = Get-NodeText -Parent $fontNode -RelativeXPath './id'
    $fullName = Get-NodeText -Parent $fontNode -RelativeXPath './properties/fullName'
    $familyName = Get-NodeText -Parent $fontNode -RelativeXPath './properties/familyName'

    $preferredLocale = Get-PreferredLocaleNode -FontNode $fontNode
    if ($null -ne $preferredLocale) {
        $localizedFullName = Get-NodeText -Parent $preferredLocale -RelativeXPath './fullName'
        $localizedFamilyName = Get-NodeText -Parent $preferredLocale -RelativeXPath './familyName'

        if (-not [string]::IsNullOrWhiteSpace($localizedFullName)) {
            $fullName = $localizedFullName
        }
        if (-not [string]::IsNullOrWhiteSpace($localizedFamilyName)) {
            $familyName = $localizedFamilyName
        }
    }

    $resultName = if ([string]::IsNullOrWhiteSpace($fullName)) {
        '-'
    } else {
        [regex]::Replace($fullName, '\s+', ' ')
    }

    # IDs are expected to be numeric. This also prevents a malformed ID from
    # escaping the Adobe cache directories through path traversal.
    if ($id -notmatch '^\d+$') {
        Write-FontResult -Status 'INVALID' -Id $id -RelativePath $resultName -Level Warning
        $failedCount++
        continue
    }

    $encryptedPath = Join-Path $encryptedDirectory $id
    if (-not (Test-Path -LiteralPath $encryptedPath -PathType Leaf)) {
        Write-FontResult -Status 'NOT FOUND' -Id $id -RelativePath $resultName
        $missingEncryptedCount++
        continue
    }

    $decryptedPath = Join-Path $decryptedDirectory $id
    if (-not (Test-Path -LiteralPath $decryptedPath -PathType Leaf)) {
        Write-FontResult -Status 'ENCRYPTED ONLY' -Id $id -RelativePath $resultName
        $missingDecryptedCount++
        continue
    }

    $safeFullName = ConvertTo-SafePathPart -Name $fullName -Fallback $id
    $fontOutputDirectory = $outputDirectory
    $relativeDestination = "$safeFullName.otf"

    if (-not [string]::IsNullOrWhiteSpace($familyName)) {
        $safeFamilyName = ConvertTo-SafePathPart -Name $familyName -Fallback 'Unknown Family'
        $fontOutputDirectory = Join-Path $outputDirectory $safeFamilyName
        $relativeDestination = Join-Path $safeFamilyName "$safeFullName.otf"
    }

    $destinationPath = Join-Path $outputDirectory $relativeDestination

    try {
        if (-not (Test-Path -LiteralPath $fontOutputDirectory -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $fontOutputDirectory -Force
        }

        Copy-Item -LiteralPath $decryptedPath -Destination $destinationPath -Force
        # Copy-Item can preserve the Hidden/System attributes from Adobe's cache.
        # The exported font should be a normal, visible file.
        (Get-Item -LiteralPath $destinationPath -Force).Attributes = [System.IO.FileAttributes]::Normal
        Write-FontResult -Status 'EXPORTED' -Id $id -RelativePath $relativeDestination
        $exportedCount++
    } catch {
        Write-FontResult -Status 'FAILED' -Id $id -RelativePath $resultName -Level Warning
        $failedCount++
    }
}

Write-Log ''
Write-Log 'Finished.'
Write-Log "Exported: $exportedCount"
Write-Log "Missing from encrypted cache: $missingEncryptedCount"
Write-Log "Encrypted only (no decrypted file): $missingDecryptedCount"
Write-Log "Failed: $failedCount"

if ($failedCount -gt 0) {
    Complete-Script -ExitCode 5
}

Complete-Script -ExitCode 0
