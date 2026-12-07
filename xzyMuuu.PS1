#powershell.EXE
$ErrorActionPreference = "Stop"

# ------------------------------------------------------------
# 0. CONSOLE
# ------------------------------------------------------------
try {
    [Console]::OutputEncoding =
        New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding =
        New-Object System.Text.UTF8Encoding($false)
}
catch {}

Clear-Host

function Write-Section {
    param([string]$Message)
    Write-Host ""
    Write-Host ("=" * 65) -ForegroundColor DarkCyan
    Write-Host " $Message" -ForegroundColor Cyan
    Write-Host ("=" * 65) -ForegroundColor DarkCyan
}

function Write-Info {
    param([string]$Message)
    Write-Host $Message -ForegroundColor White
}

function Write-Good {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Green
}

function Write-Warn {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Yellow
}

# ------------------------------------------------------------
# BASE PATH RESOLUTION HELPER
#   - 상대경로 → BasePath 조인
#   - 절대경로(K:\..., \\...) → 그대로
# ------------------------------------------------------------
function Resolve-InputPath {
    param(
        [string]$Path,
        [string]$Base
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { return "" }
    $Path = $Path.Trim().Trim('"')
    if ($Path -match '^[A-Za-z]:\\' -or $Path -match '^\\\\') {
        return $Path
    }
    return (Join-Path $Base $Path)
}

# ------------------------------------------------------------
# 1. CONFIGURATION
# ------------------------------------------------------------
Write-Section "MULTI-FILE BINARY MERGER"

# FIXED BASE PATH
$BasePath = "K:\IU0728\0728\wsl-A\audio_raw"

Write-Info "Base path: $BasePath"

if (-not (Test-Path -LiteralPath $BasePath -PathType Container)) {
    Write-Warn "Base path does not exist: $BasePath"
    Write-Warn "Relative paths will fail. Absolute paths still work."
}
else {
    Write-Good "Base path OK."
}

$macKeyHex = "00112233445566778899AABBCCDDEEFF"

# Replace the demonstration key with a private key.
# The same key is required for later verification.

$magicText = "VIDEOMAC"
$version = [byte]1

$uuidText = "7B8A9C10-1122-3344-5566-778899AABBCC"
$uuid = [Guid]::Parse($uuidText)

# ------------------------------------------------------------
# 2. MAC KEY HEX CONVERSION
# ------------------------------------------------------------
Write-Section "MAC KEY"

if ($macKeyHex -notmatch '^[0-9A-Fa-f]{32}$') {
    throw "MAC key must contain exactly 32 HEX characters."
}

[byte[]]$macKey = New-Object byte[] 16

for ($i = 0; $i -lt 16; $i++) {
    $hexIndex = $i * 2
    $macKey[$i] = [Convert]::ToByte(
        $macKeyHex.Substring($hexIndex, 2),
        16
    )
}

Write-Info "MAC KEY HEX:"
Write-Info $macKeyHex

Write-Info "MAC KEY BYTES:"
Write-Info (($macKey | ForEach-Object {
    $_.ToString("X2")
}) -join " ")

# ------------------------------------------------------------
# 3. INPUT FILE COUNT
# ------------------------------------------------------------
Write-Section "FILE COUNT"

# ★ while → for 교체
$validCount = $false
$inputCount = 0

for ($attempt = 0; -not $validCount -or $inputCount -lt 1; $attempt++) {

    $inputCountText = Read-Host "Enter number of files to merge"

    $inputCount = 0
    $validCount = [int]::TryParse(
        $inputCountText,
        [ref]$inputCount
    )

    if (-not $validCount -or $inputCount -lt 1) {
        Write-Warn "Enter an integer greater than zero."
    }
}

# ------------------------------------------------------------
# 4. CREATE FILENAME ARRAY
# ------------------------------------------------------------
Write-Section "FILENAME ARRAY"

Write-Info "Relative paths are resolved against:"
Write-Info "  $BasePath"
Write-Info "Absolute paths (K:\... or \\...) are used as-is."
Write-Host ""

[string[]]$fileArray = New-Object string[] $inputCount

for ($i = 0; $i -lt $inputCount; $i++) {

    # ★ while ($true) → for 교체
    $fileAccepted = $false

    for ($attempt = 0; -not $fileAccepted; $attempt++) {

        $enteredPath = Read-Host (
            "Enter path for file [{0}/{1}] (relative to base, or absolute)" -f
            ($i + 1), $inputCount
        )

        if ([string]::IsNullOrWhiteSpace($enteredPath)) {
            Write-Warn "File path cannot be empty."
            continue
        }

        $resolvedInput = Resolve-InputPath -Path $enteredPath -Base $BasePath
        Write-Info ("  -> Resolved: " + $resolvedInput)

        if (-not (Test-Path -LiteralPath $resolvedInput -PathType Leaf)) {
            Write-Warn "File does not exist: $resolvedInput"
            continue
        }

        $resolvedPath = (
            Resolve-Path -LiteralPath $resolvedInput
        ).ProviderPath

        if ([IO.Path]::GetFullPath($resolvedPath) -eq
            [IO.Path]::GetFullPath($MyInvocation.MyCommand.Path)) {
            Write-Warn "The merger script cannot be an input file."
            continue
        }

        $fileArray[$i] = $resolvedPath
        $fileAccepted = $true
    }
}

# ------------------------------------------------------------
# 5. DISPLAY INPUT ARRAY
# ------------------------------------------------------------
Write-Section "INPUT FILE ARRAY"

for ($i = 0; $i -lt $fileArray.Length; $i++) {
    Write-Info ("[{0}] {1}" -f ($i + 1), $fileArray[$i])
}

# ------------------------------------------------------------
# 6. OUTPUT FILE
# ------------------------------------------------------------
Write-Section "OUTPUT FILE"

Write-Info "Relative paths are resolved against:"
Write-Info "  $BasePath"
Write-Info "Absolute paths are used as-is."
Write-Host ""

$outputPathInput = Read-Host "Enter output MP4 path (relative to base, or absolute)"

if ([string]::IsNullOrWhiteSpace($outputPathInput)) {
    throw "Output path cannot be empty."
}

$outputPath = Resolve-InputPath -Path $outputPathInput -Base $BasePath
Write-Info ("  -> Resolved: " + $outputPath)

$outputPath = [IO.Path]::GetFullPath($outputPath)
$outputDirectory = [IO.Path]::GetDirectoryName($outputPath)

if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
    throw "Output directory does not exist: $outputDirectory"
}

foreach ($source in $fileArray) {
    if ([IO.Path]::GetFullPath($source) -eq $outputPath) {
        throw "Output file cannot be one of the input files."
    }
}

if (Test-Path -LiteralPath $outputPath) {
    throw "Output file already exists. Choose another filename."
}

# ------------------------------------------------------------
# 7. BACKUP / REPORT PATHS
# ------------------------------------------------------------
$reportDirectory = Join-Path $outputDirectory "MergeReport"

if (-not (Test-Path -LiteralPath $reportDirectory)) {
    New-Item -ItemType Directory `
        -Path $reportDirectory | Out-Null
}

$reportPath = Join-Path $reportDirectory (
    [IO.Path]::GetFileNameWithoutExtension($outputPath) +
    "_report.txt"
)

# ------------------------------------------------------------
# 8. REPORT BUFFER
# ------------------------------------------------------------
$report = New-Object System.Collections.Generic.List[string]

function Add-Report {
    param([string]$Message)
    $report.Add($Message)
}

Add-Report "MULTI-FILE BINARY MERGER REPORT"
Add-Report ("Date: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss"))
Add-Report ("BasePath: " + $BasePath)
Add-Report ("Output: " + $outputPath)
Add-Report ""

# ------------------------------------------------------------
# 9. VALIDATE INPUT FILES
# ------------------------------------------------------------
Write-Section "INPUT VALIDATION"

$totalInputBytes = [Int64]0
$fileRecords = New-Object System.Collections.Generic.List[object]

for ($i = 0; $i -lt $fileArray.Length; $i++) {

    $item = Get-Item -LiteralPath $fileArray[$i]

    if ($item.Length -le 0) {
        throw "Empty input file: $($item.FullName)"
    }

    $totalInputBytes += [Int64]$item.Length

    $record = [PSCustomObject]@{
        Index = $i + 1
        Name  = $item.Name
        Path  = $item.FullName
        Size  = [Int64]$item.Length
    }

    $fileRecords.Add($record)

    Write-Good (
        "[{0}] {1} | {2} bytes" -f
        ($i + 1), $item.Name, $item.Length
    )

    Add-Report (
        "INPUT {0}: {1} | {2} bytes" -f
        ($i + 1), $item.FullName, $item.Length
    )
}

# ------------------------------------------------------------
# 10. METADATA LAYOUT
# ------------------------------------------------------------
# UUID trailer:
#
# BOX SIZE       4 bytes
# BOX TYPE       4 bytes
# UUID          16 bytes
# MAGIC          8 bytes
# VERSION        1 byte
# MAC            8 bytes
#
# TOTAL         41 bytes

$metadataLength = [Int64]41

Write-Section "METADATA LAYOUT"

Write-Info "BOX SIZE       : 4 bytes"
Write-Info "BOX TYPE       : 4 bytes"
Write-Info "UUID           : 16 bytes"
Write-Info "MAGIC          : 8 bytes"
Write-Info "VERSION        : 1 byte"
Write-Info "MAC            : 8 bytes"
Write-Info "TOTAL          : 41 bytes"

# ------------------------------------------------------------
# 11. CREATE OUTPUT STREAM
# ------------------------------------------------------------
Write-Section "BINARY CONCATENATION"

$outputStream = $null
$bufferSize = 1MB
[byte[]]$buffer = New-Object byte[] $bufferSize
$totalWritten = [Int64]0

try {

    $outputStream = [IO.File]::Open(
        $outputPath,
        [IO.FileMode]::CreateNew,
        [IO.FileAccess]::Write,
        [IO.FileShare]::None
    )

    for ($i = 0; $i -lt $fileArray.Length; $i++) {

        $sourcePath = $fileArray[$i]

        Write-Section (
            "MERGING FILE {0}/{1}" -f
            ($i + 1), $fileArray.Length
        )

        $inputStream = [IO.File]::Open(
            $sourcePath,
            [IO.FileMode]::Open,
            [IO.FileAccess]::Read,
            [IO.FileShare]::Read
        )

        try {

            [Int64]$fileBytes = 0

            # ★ while → for 교체
            for (
                $read = $inputStream.Read($buffer, 0, $buffer.Length);
                $read -gt 0;
                $read = $inputStream.Read($buffer, 0, $buffer.Length)
            ) {

                $outputStream.Write(
                    $buffer,
                    0,
                    $read
                )

                $fileBytes += [Int64]$read
                $totalWritten += [Int64]$read
            }

            if ($fileBytes -ne $fileRecords[$i].Size) {
                throw "Input read size mismatch: $sourcePath"
            }

            Write-Good (
                "Written: {0} bytes" -f $fileBytes
            )
        }
        finally {
            $inputStream.Dispose()
        }
    }

    $outputStream.Flush()

    # --------------------------------------------------------
    # 12. CALCULATE MAC OVER CONCATENATED ORIGINAL BYTES
    # --------------------------------------------------------
    Write-Section "MACTRIPLEDES CALCULATION"

    $outputStream.Dispose()
    $outputStream = $null

    $macAlgorithm = New-Object System.Security.Cryptography.MACTripleDES

    try {

        $macAlgorithm.Key = $macKey

        if ($macAlgorithm.HashSize -ne 64) {
            throw "Unexpected MAC hash size."
        }

        $macInput = [IO.File]::OpenRead($outputPath)

        try {

            [byte[]]$macBuffer = New-Object byte[] 1MB

            # ★ while → for 교체
            for (
                $read = $macInput.Read($macBuffer, 0, $macBuffer.Length);
                $read -gt 0;
                $read = $macInput.Read($macBuffer, 0, $macBuffer.Length)
            ) {

                [void]$macAlgorithm.TransformBlock(
                    $macBuffer,
                    0,
                    $read,
                    $macBuffer,
                    0
                )
            }

            [byte[]]$emptyBytes = New-Object byte[] 0

            [void]$macAlgorithm.TransformFinalBlock(
                $emptyBytes,
                0,
                0
            )

            [byte[]]$macBytes = $macAlgorithm.Hash

            $macHex = [BitConverter]::ToString(
                $macBytes
            ).Replace("-", "")
        }
        finally {
            $macInput.Dispose()
        }
    }
    finally {
        $macAlgorithm.Dispose()
    }

    if ($macBytes.Length -ne 8) {
        throw "MAC must be exactly 8 bytes."
    }

    Write-Good "MAC HEX:"
    Write-Host $macHex -ForegroundColor Yellow

    # --------------------------------------------------------
    # 13. UUID METADATA BYTE CONSTRUCTION
    # --------------------------------------------------------
    Write-Section "UUID METADATA CONSTRUCTION"

    [byte[]]$boxSizeBytes = @(
        0x00, 0x00, 0x00, 0x29
    )

    [byte[]]$boxTypeBytes = @(
        0x75, 0x75, 0x69, 0x64
    )

    [byte[]]$uuidBytes = $uuid.ToByteArray()

    [byte[]]$magicBytes = [Text.Encoding]::ASCII.GetBytes(
        $magicText
    )

    [byte[]]$versionBytes = @($version)

    [byte[]]$trailer = New-Object byte[] 41

    $offset = 0

    [Array]::Copy($boxSizeBytes, 0, $trailer, $offset, 4)
    $offset += 4

    [Array]::Copy($boxTypeBytes, 0, $trailer, $offset, 4)
    $offset += 4

    [Array]::Copy($uuidBytes, 0, $trailer, $offset, 16)
    $offset += 16

    [Array]::Copy($magicBytes, 0, $trailer, $offset, 8)
    $offset += 8

    [Array]::Copy($versionBytes, 0, $trailer, $offset, 1)
    $offset += 1

    [Array]::Copy($macBytes, 0, $trailer, $offset, 8)

    if ($trailer.Length -ne 41) {
        throw "Metadata trailer length error."
    }

    # --------------------------------------------------------
    # 14. APPEND METADATA
    # --------------------------------------------------------
    Write-Section "APPENDING METADATA"

    $appendStream = [IO.File]::Open(
        $outputPath,
        [IO.FileMode]::Append,
        [IO.FileAccess]::Write,
        [IO.FileShare]::None
    )

    try {
        $appendStream.Write(
            $trailer,
            0,
            $trailer.Length
        )
        $appendStream.Flush()
    }
    finally {
        $appendStream.Dispose()
    }

    # --------------------------------------------------------
    # 15. FULL HEX OUTPUT
    # --------------------------------------------------------
    Write-Section "METADATA HEX DUMP"

    Write-Info "OFFSET | HEX BYTES"

    for ($i = 0; $i -lt $trailer.Length; $i += 16) {

        $end = [Math]::Min(
            $i + 16,
            $trailer.Length
        )

        $hexParts = @()

        for ($j = $i; $j -lt $end; $j++) {
            $hexParts += $trailer[$j].ToString("X2")
        }

        $hexLine = $hexParts -join " "

        Write-Host (
            "{0:X8} | {1}" -f $i, $hexLine
        ) -ForegroundColor Cyan

        Add-Report (
            "{0:X8} | {1}" -f $i, $hexLine
        )
    }

    # --------------------------------------------------------
    # 16. NAMED FILE LIST METADATA
    # --------------------------------------------------------
    Write-Section "FILENAME ARRAY HEX"

    foreach ($record in $fileRecords) {

        [byte[]]$nameBytes = [Text.Encoding]::UTF8.GetBytes(
            $record.Name
        )

        $nameHex = [BitConverter]::ToString(
            $nameBytes
        ).Replace("-", "")

        Write-Info ("FILE: " + $record.Name)
        Write-Info ("NAME HEX: " + $nameHex)

        Add-Report ("FILE: " + $record.Name)
        Add-Report ("NAME HEX: " + $nameHex)
    }

    # --------------------------------------------------------
    # 17. READ-BACK METADATA VALIDATION
    # --------------------------------------------------------
    Write-Section "READ-BACK VALIDATION"

    $verifyStream = [IO.File]::OpenRead($outputPath)

    try {

        if ($verifyStream.Length -lt 41) {
            throw "Output file is too short."
        }

        $verifyStream.Position = $verifyStream.Length - 41

        [byte[]]$readTrailer = New-Object byte[] 41

        # ★ while → for 교체
        #   $n 은 body에서 정의되며, increment($readTotal += $n)는
        #   body 실행 후에 일어나므로 안전하다.
        $n = 0
        for (
            $readTotal = 0;
            $readTotal -lt 41;
            $readTotal += $n
        ) {

            $n = $verifyStream.Read(
                $readTrailer,
                $readTotal,
                41 - $readTotal
            )

            if ($n -le 0) {
                throw "Unexpected end of metadata."
            }
        }

        $readHex = [BitConverter]::ToString(
            $readTrailer
        ).Replace("-", "")

        $expectedHex = [BitConverter]::ToString(
            $trailer
        ).Replace("-", "")

        if ($readHex -ne $expectedHex) {
            throw "Metadata read-back mismatch."
        }

        $readBoxType = [Text.Encoding]::ASCII.GetString(
            $readTrailer,
            4,
            4
        )

        $readMagic = [Text.Encoding]::ASCII.GetString(
            $readTrailer,
            24,
            8
        )

        $readVersion = $readTrailer[32]

        $readMacHex = [BitConverter]::ToString(
            $readTrailer,
            33,
            8
        ).Replace("-", "")

        if ($readBoxType -ne "uuid") {
            throw "UUID box type validation failed."
        }

        if ($readMagic -ne $magicText) {
            throw "Magic validation failed."
        }

        if ($readVersion -ne $version) {
            throw "Version validation failed."
        }

        if ($readMacHex -ne $macHex) {
            throw "MAC value read-back mismatch."
        }

        Write-Good "METADATA READ-BACK: PASS"
        Write-Good "BOX TYPE: $readBoxType"
        Write-Good "MAGIC: $readMagic"
        Write-Good "VERSION: $readVersion"
        Write-Good "MAC: $readMacHex"
    }
    finally {
        $verifyStream.Dispose()
    }

    # --------------------------------------------------------
    # 18. FINAL FILE INFORMATION
    # --------------------------------------------------------
    Write-Section "FINAL FILE INFORMATION"

    $finalItem = Get-Item -LiteralPath $outputPath

    $expectedSize = $totalInputBytes + 41

    if ($finalItem.Length -ne $expectedSize) {
        throw "Final output size mismatch."
    }

    Write-Good ("Output file: " + $finalItem.FullName)

    Write-Good (
        "Original combined bytes: {0}" -f
        $totalInputBytes
    )

    Write-Good "Metadata bytes: 41"

    Write-Good (
        "Final file size: {0}" -f
        $finalItem.Length
    )

    Write-Good "FINAL STATUS: PASS"

    Add-Report ""
    Add-Report "FINAL STATUS: PASS"
    Add-Report ("Original combined bytes: " + $totalInputBytes)
    Add-Report "Metadata bytes: 41"
    Add-Report ("Final size: " + $finalItem.Length)
    Add-Report ("MAC: " + $macHex)
    Add-Report ("UUID: " + $uuidText)
}
catch {

    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red

    Add-Report ""
    Add-Report ("ERROR: " + $_.Exception.Message)

    throw
}
finally {

    if ($null -ne $outputStream) {
        $outputStream.Dispose()
    }

    try {
        if ($report.Count -gt 0) {
            $report | Out-File `
                -LiteralPath $reportPath `
                -Encoding UTF8
        }
    }
    catch {
        Write-Warn "Report could not be saved."
    }
}

Write-Section "PROCESS COMPLETED"

Write-Info ("Report: " + $reportPath)
Write-Info "SHA-256: NOT USED"
