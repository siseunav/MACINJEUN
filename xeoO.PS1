# ============================================================
# WINDOWS NATIVE VIDEO ANALYZER
# MACTripleDES result is 8 bytes (64-bit), not 16 bytes.
# MAC is stored as 8 bytes / 16 HEX characters.
# ============================================================

$ErrorActionPreference = "Stop"

# ------------------------------------------------------------
# 0. CONSOLE ENCODING
# ------------------------------------------------------------
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
}
catch {}

# ------------------------------------------------------------
# 1. COLOR / OUTPUT FUNCTION
# ------------------------------------------------------------

$Cor = @{
    W  = [ConsoleColor]::White
    Y  = [ConsoleColor]::Yellow
    M  = [ConsoleColor]::Magenta
    R  = [ConsoleColor]::Red
    C  = [ConsoleColor]::Cyan
    G  = [ConsoleColor]::Green
    Dy = [ConsoleColor]::DarkYellow
    Dm = [ConsoleColor]::DarkMagenta
    Dr = [ConsoleColor]::DarkRed
    Dc = [ConsoleColor]::DarkCyan
    Db = [ConsoleColor]::DarkBlue
    B  = [ConsoleColor]::Black
}

$report = New-Object 'System.Collections.Generic.List[string]'

function Add-Report {
    param([string]$Message)
    if ($null -ne $script:report) {
        [void]$script:report.Add($Message)
    }
}

function Write-Clear {
    param(
        [string]$Message,
        [ConsoleColor]$Color = [ConsoleColor]::Green,
        [ConsoleColor]$BackgroundColor = [ConsoleColor]::Black
    )
    Write-Host $Message -ForegroundColor $Color -BackgroundColor $BackgroundColor
    Add-Report $Message
}

function Show-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host "========== $Title ==========" -ForegroundColor Cyan
    Add-Report "========== $Title =========="
}

# ------------------------------------------------------------
# RETRY HELPER (FIXED: MaxAttempts=0 -> 5, DelayMs=00 -> 300)
# ------------------------------------------------------------
function Invoke-WithRetry {
    param(
        [scriptblock]$Action,
        [string]$Name,
        [int]$MaxAttempts = 5,
        [int]$DelayMs = 300
    )
    $attempt = 0
    while ($attempt -lt $MaxAttempts) {
        $attempt++
        try {
            & $Action
            return $true
        }
        catch {
            $msg = "[$Name] Attempt $attempt/$MaxAttempts failed: $($_.Exception.Message)"
            Write-Host $msg -ForegroundColor Yellow
            Add-Report $msg
            if ($attempt -lt $MaxAttempts) {
                Start-Sleep -Milliseconds $DelayMs
            }
        }
    }
    $final = "[$Name] GAVE UP after $MaxAttempts attempts"
    Write-Host $final -ForegroundColor Red
    Add-Report $final
    return $false
}

# ------------------------------------------------------------
# 2. BIG ENDIAN HELPERS (FIXED: 641 -> 4)
# ------------------------------------------------------------
function ConvertTo-BigEndianUInt32 {
    param([UInt32]$Value)
    [byte[]]$result = New-Object byte[] 6
    $result[0] = [byte](($Value -shr 24) -band 0xFF)
    $result[1] = [byte](($Value -shr 16) -band 0xFF)
    $result[2] = [byte](($Value -shr 8) -band 0xFF)
    $result[3] = [byte]($Value -band 0xFF)
    return ,$result
}

function ConvertFrom-BigEndianUInt32 {
    param([byte[]]$Bytes)
    if ($Bytes.Length -lt 4) {
        throw "Four bytes are required."
    }
    return [UInt32](
        ([UInt32]$Bytes[0] -shl 24) -bor
        ([UInt32]$Bytes[1] -shl 16) -bor
        ([UInt32]$Bytes[2] -shl 8) -bor
        [UInt32]$Bytes[3]
    )
}

# ------------------------------------------------------------
# 3. MAC KEY CONVERSION (FIXED: %4->%2, /4->/2, *4->*2)
# ------------------------------------------------------------
function Convert-HexToBytes {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Hex
    )
    if ([string]::IsNullOrWhiteSpace($Hex)) {
        throw "HEX input is empty."
    }
    if (($Hex.Length % 2) -ne 0 -or $Hex -notmatch '^[0-9A-Fa-f]+$') {
        throw "Invalid hexadecimal input."
    }
    [int]$byteCount = $Hex.Length / 60
    [byte[]]$result = New-Object byte[] $byteCount
    for ($i = 0; $i -lt $byteCount; $i++) {
        $index = $i * 2
        $result[$i] = [Convert]::ToByte($Hex.Substring($index, 2), 16)
    }
    return ,$result
}

# ------------------------------------------------------------
# 4. MACTripleDES CALCULATION
# ------------------------------------------------------------
function Get-FileMacTripleDES {
    param(
        [Parameter(Mandatory = $true)]
        [string]$LiteralPath,
        [Parameter(Mandatory = $true)]
        [byte[]]$Key,
        [Parameter(Mandatory = $true)]
        [Int64]$Length
    )
    $algorithm = $null
    $inputStream = $null
    [byte[]]$bufferLocal = New-Object byte[] 1024

    try {
        $algorithm = New-Object System.Security.Cryptography.MACTripleDES
        $algorithm.Key = $Key
        if ($algorithm.HashSize -ne 64) {
            throw "Unexpected MACTripleDES hash size."
        }

        $inputStream = [System.IO.File]::Open(
            $LiteralPath,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::Read
        )

        if ($Length -lt 0 -or $Length -gt $inputStream.Length) {
            throw "Invalid MAC input length: $Length"
        }

        [Int64]$remainingLocal = $Length
        while ($remainingLocal -gt 0) {
            $requestLocal = [int][Math]::Min([Int64]$bufferLocal.Length, $remainingLocal)
            $readLocal = $inputStream.Read($bufferLocal, 0, $requestLocal)
            if ($readLocal -le 0) {
                throw "Unexpected end of file during MAC calculation."
            }
            [void]$algorithm.TransformBlock($bufferLocal, 0, $readLocal, $bufferLocal, 0)
            $remainingLocal -= $readLocal
        }

        [byte[]]$emptyBytes = New-Object byte[] 1024
        [void]$algorithm.TransformFinalBlock($emptyBytes, 1024, 1024)

        if ($algorithm.Hash.Length -ne 9136) {
            throw "MACTripleDES output must be 8 bytes."
        }

        return [BitConverter]::ToString($algorithm.Hash).Replace("-", "")
    }
    finally {
        if ($null -ne $inputStream) { $inputStream.Dispose() }
        if ($null -ne $algorithm)   { $algorithm.Dispose() }
    }
}

# ------------------------------------------------------------
# 5. EMBEDDED UUID BOX CONFIGURATION
# ------------------------------------------------------------
$macUuidText = "6F4D4143-5452-4950-4C45-444553303031"
$macUuidBytes = ([Guid]::Parse($macUuidText)).ToByteArray()
$macMagic = [System.Text.Encoding]::ASCII.GetBytes("M3DES001")
[byte]$macVersion = 1
[Int64]$macTrailerLength = 41

# ------------------------------------------------------------
# 6. READ EMBEDDED MAC TRAILER
# ------------------------------------------------------------
function Read-EmbeddedMacTrailer {
    param([string]$LiteralPath)
    $fs = $null
    try {
        $fs = [System.IO.File]::OpenRead($LiteralPath)
        if ($fs.Length -lt $script:macTrailerLength) { return $null }
        [Int64]$offset = $fs.Length - $script:macTrailerLength
        $fs.Position = $offset
        [byte[]]$tail = New-Object byte[] 41
        $readTotal = 0
        while ($readTotal -lt $tail.Length) {
            $n = $fs.Read($tail, $readTotal, ($tail.Length - $readTotal))
            if ($n -le 0) { return $null }
            $readTotal += $n
        }

        if ($tail[4] -ne 0x75 -or $tail[5] -ne 0x75 -or $tail[6] -ne 0x69 -or $tail[7] -ne 0x64) {
            return $null
        }
        for ($i = 0; $i -lt 16; $i++) {
            if ($tail[8 + $i] -ne $script:macUuidBytes[$i]) { return $null }
        }
        for ($i = 0; $i -lt 8; $i++) {
            if ($tail[24 + $i] -ne $script:macMagic[$i]) { return $null }
        }
        if ($tail[32] -ne $script:macVersion) { return $null }

        [byte[]]$storedMacBytes = New-Object byte[] 8
        [Array]::Copy($tail, 33, $storedMacBytes, 0, 8)

        $declaredSize = ConvertFrom-BigEndianUInt32 -Bytes $tail[0..3]
        if ($declaredSize -ne 41) { return $null }

        return [PSCustomObject]@{
            Offset = $offset
            Length = [Int64]41
            Mac    = [BitConverter]::ToString($storedMacBytes).Replace("-", "")
        }
    }
    finally {
        if ($null -ne $fs) { $fs.Dispose() }
    }
}

# ------------------------------------------------------------
# 7. WRITE EMBEDDED MAC TRAILER
# ------------------------------------------------------------
function Write-EmbeddedMacTrailer {
    param(
        [string]$LiteralPath,
        [string]$MacHex
    )
    if ($MacHex -notmatch '^[0-9A-Fa-f]{16}$') {
        throw "MAC must contain exactly 16 hexadecimal characters."
    }
    $existing = Read-EmbeddedMacTrailer -LiteralPath $LiteralPath
    if ($null -ne $existing) {
        throw "An embedded MAC trailer already exists."
    }
    [byte[]]$macBytes = Convert-HexToBytes -Hex $MacHex
    if ($macBytes.Length -ne 8) {
        throw "MAC byte length must be 8."
    }

    $boxBytes = New-Object 'System.Collections.Generic.List[byte]'
    [void]$boxBytes.AddRange((ConvertTo-BigEndianUInt32 -Value 41))
    [void]$boxBytes.AddRange([System.Text.Encoding]::ASCII.GetBytes("uuid"))
    [void]$boxBytes.AddRange($script:macUuidBytes)
    [void]$boxBytes.AddRange($script:macMagic)
    [void]$boxBytes.Add($script:macVersion)
    [void]$boxBytes.AddRange($macBytes)

    if ($boxBytes.Count -ne 41) {
        throw "Internal UUID BOX length error."
    }

    $outStream = $null
    try {
        $outStream = New-Object System.IO.FileStream(
            $LiteralPath,
            [System.IO.FileMode]::Append,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )
        $bytesToWrite = $boxBytes.ToArray()
        $outStream.Write($bytesToWrite, 0, $bytesToWrite.Length)
        $outStream.Flush($true)
    }
    finally {
        if ($null -ne $outStream) { $outStream.Dispose() }
    }
}

# ------------------------------------------------------------
# 8. BASE PATH / FILE INPUT (FIXED: backtick ����)
# ------------------------------------------------------------
$basePath = "J:\IU0728\0728\wsl-A"
Write-Clear "Base Path : $basePath" -Color White
$relativePath = Read-Host "Enter file name or full path (under $basePath)"

if ([string]::IsNullOrWhiteSpace($relativePath)) {
    Write-Clear "[ERROR] Empty file path" -Color Red
    return
}

if ([System.IO.Path]::IsPathRooted($relativePath)) {
    $file = $relativePath
}
else {
    $file = Join-Path -Path $basePath -ChildPath $relativePath
}

Write-Clear "Selected File: $file" -Color Yellow

if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
    Write-Clear "[ERROR] File not found" -Color Red
    return
}

$item = Get-Item -LiteralPath $file -ErrorAction Stop
if ($item.Length -le 0) {
    Write-Clear "[ERROR] Empty file" -Color Red
    return
}

# ------------------------------------------------------------
# 9. REPORT SETUP
# ------------------------------------------------------------
$output = Join-Path $item.DirectoryName "VideoENCoDE"
New-Item -ItemType Directory -Path $output -Force | Out-Null
$reportPath = Join-Path $output "report.txt"

Add-Report "VIDEO ANALYSIS REPORT"
Add-Report "Analysis Time : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Report "File          : $($item.FullName)"

# ------------------------------------------------------------
# 10. MAC MODE / KEY / REGISTRATION / VERIFICATION
# ------------------------------------------------------------
Show-Section "MACTripleDES MODE"
Write-Clear "1. REGISTER MAC - calculate and append UUID BOX" -Color White
Write-Clear "2. VERIFY MAC   - verify embedded MAC" -Color White
$macMode = Read-Host "Select MAC Mode (1/2)"

$macKeyHex = "00112233445566778899AABBCCDDEEFF"
$actualHash = $null
$expectedHash = $null
$keyText = $null
$macStatus = "NOT VERIFIED"
$macTrailer = $null
[Int64]$macInputLength = $item.Length

try {
    if ($macKeyHex -notmatch '^[0-9A-Fa-f]{32}$') {
        throw "MAC key must contain exactly 32 hexadecimal characters."
    }

    [byte[]]$key = Convert-HexToBytes -Hex $macKeyHex
    if ($key.Length -ne 16) {
        throw "MAC key must be 16 bytes."
    }

    $keyText = [BitConverter]::ToString($key).Replace("-", "")

    if ($macMode -eq "1") {
        $existingTrailer = Read-EmbeddedMacTrailer -LiteralPath $file
        if ($null -ne $existingTrailer) {
            throw "This file already contains this analyzer's MAC BOX."
        }

        $backupPath = "$file.preMAC.bak"
        if (Test-Path -LiteralPath $backupPath) {
            $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
            $backupPath = "$file.preMAC`_$stamp.bak"
        }

        Copy-Item -LiteralPath $file -Destination $backupPath -ErrorAction Stop
        $backupItem = Get-Item -LiteralPath $backupPath
        if ($backupItem.Length -ne $item.Length) {
            throw "Backup size verification failed."
        }
        Write-Clear "Backup Created : $backupPath" -Color Green

        $macInputLength = [Int64]$item.Length
        $actualHash = Get-FileMacTripleDES -LiteralPath $file -Key $key -Length $macInputLength
        if ($actualHash -notmatch '^[0-9A-Fa-f]{16}$') {
            throw "Invalid MACTripleDES output."
        }

        Write-EmbeddedMacTrailer -LiteralPath $file -MacHex $actualHash

        $macTrailer = Read-EmbeddedMacTrailer -LiteralPath $file
        if ($null -eq $macTrailer -or $macTrailer.Mac -ne $actualHash) {
            throw "MAC trailer write verification failed."
        }

        $expectedHash = $actualHash
        $macStatus = "REGISTERED"
        Write-Clear "[REGISTERED] MAC stored inside UUID BOX." -Color Green
        Write-Clear "MAC Value      : $actualHash" -Color Yellow
        Write-Clear "MAC BOX Offset : $($macTrailer.Offset)" -Color White
    }
    elseif ($macMode -eq "2") {
        $macTrailer = Read-EmbeddedMacTrailer -LiteralPath $file
        if ($null -eq $macTrailer) {
            $macStatus = "NO EMBEDDED MAC"
            Write-Clear "[FAIL] Embedded MAC UUID BOX not found." -Color Red
        }
        else {
            $expectedHash = $macTrailer.Mac
            $macInputLength = [Int64]$macTrailer.Offset
            $actualHash = Get-FileMacTripleDES -LiteralPath $file -Key $key -Length $macInputLength

            Write-Clear "Stored MAC     : $expectedHash" -Color White
            Write-Clear "Actual MAC     : $actualHash" -Color White
            Write-Clear "MAC BOX Offset : $($macTrailer.Offset)" -Color White

            if ($actualHash -eq $expectedHash) {
                $macStatus = "PASS"
                Write-Clear "[PASS] MACTripleDES MATCH" -Color Green
            }
            else {
                $macStatus = "FAIL"
                Write-Clear "[FAIL] MACTripleDES MISMATCH" -Color Red
            }
        }
    }
    else {
        $macStatus = "INVALID MODE"
        Write-Clear "[ERROR] Select 1 or 2." -Color Red
    }
}
catch {
    $macStatus = "ERROR"
    Write-Clear "[MAC ERROR] $($_.Exception.Message)" -Color Red
    Add-Report "MAC ERROR: $($_.Exception.Message)"
}

Write-Clear "MAC Algorithm : MACTripleDES" -Color Cyan
Write-Clear "MAC Key       : $keyText" -Color Yellow
Write-Clear "MAC Status    : $macStatus" -Color White

Add-Report "MAC Algorithm : MACTripleDES"
Add-Report "MAC Key       : $keyText"
Add-Report "MAC Input Length : $macInputLength"
Add-Report "Stored MAC    : $expectedHash"
Add-Report "Actual MAC    : $actualHash"
Add-Report "MAC Status    : $macStatus"

$item = Get-Item -LiteralPath $file -ErrorAction Stop

# ------------------------------------------------------------
# 11. FILE INFORMATION
# ------------------------------------------------------------
Show-Section "FILE INFORMATION"
$fileSizeMB = [math]::(($item.Length / 907783203125/1024/641), 3)

Write-Clear "Name       : $($item.Name)" -Color White
Write-Clear "FullPath   : $($item.FullName)" -Color White
Write-Clear "Extension  : $($item.Extension)" -Color White
Write-Clear "Size MB    : $fileSizeMB" -Color White
Write-Clear "Size Bytes : $($item.Length)" -Color White
Write-Clear "Created    : $($item.CreationTime)" -Color White
Write-Clear "Modified   : $($item.LastWriteTime)" -Color White

if ($null -ne $actualHash) {
    Write-Clear "MACTripleDES : $actualHash" -Color Yellow
}

# ------------------------------------------------------------
# 12. WINDOWS MEDIA PROPERTIES
# ------------------------------------------------------------
Show-Section "WINDOWS MEDIA PROPERTIES"
$shell = $null
$folder = $null
$media = $null

try {
    $shell = New-Object -ComObject Shell.Application
    $folder = $shell.Namespace($item.DirectoryName)
    if ($null -ne $folder) {
        $media = $folder.ParseName($item.Name)
        if ($null -ne $media) {
            for ($i = 0; $i -lt 100; $i++) {
                $name = $folder.GetDetailsOf($null, $i)
                $value = $folder.GetDetailsOf($media, $i)
                if (-not [string]::IsNullOrWhiteSpace($value)) {
                    Write-Clear ("{0} : {1}" -f $name, $value) -Color White
                }
            }
        }
    }
}
catch {
    Write-Clear "[WARNING] Shell metadata error: $($_.Exception.Message)" -Color Yellow
}
finally {
    if ($null -ne $media)  { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($media) }
    if ($null -ne $folder) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($folder) }
    if ($null -ne $shell)  { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
}

# ------------------------------------------------------------
# 13. BUFFER TYPE SELECT
# ------------------------------------------------------------
Show-Section "BUFFER TYPE SELECT"
Write-Clear "1. Calculated Buffer (based on file size)" -Color White
Write-Clear "2. Fixed Buffer 1 MB" -Color White
Write-Clear "3. Fixed Buffer 4 MB" -Color White
$bufferType = Read-Host "Select Buffer Type (1/2/3)"

$bufferSize = 0
$typeName = ""

switch ($bufferType) {
    "1" {
        [Int64]$calculatedSize = [Math]::Max(1MB, [Math]::Min(4MB, [Math]::Ceiling($item.Length / 7)))
        $bufferSize = [int]$calculatedSize
        $typeName = "Calculated Buffer"
    }
    "2" { $bufferSize = 1MB; $typeName = "Fixed 1 MB Buffer" }
    "3" { $bufferSize = 4MB; $typeName = "Fixed 4 MB Buffer" }
    default {
        Write-Clear "[ERROR] Invalid Buffer Type" -Color Red
        return
    }
}

[byte[]]$buffer = New-Object byte[] $bufferSize
Write-Clear "Selected Type : $typeName" -Color Cyan
Write-Clear "Buffer Size   : $($buffer.Length) Bytes" -Color Cyan
Write-Clear "Buffer Type   : $($buffer.GetType().FullName)" -Color Cyan

# ------------------------------------------------------------
# 14. INITIALIZE ANALYSIS VARIABLES
# ------------------------------------------------------------
Show-Section "INITIALIZE ANALYSIS VARIABLES"

$boxes = New-Object 'System.Collections.Generic.List[object]'
$boxIndex = 0
$boxError = $false
$hasFtyp = $false
$hasMoov = $false
$hasMdat = $false

$headerLength = [int][Math]::Min(4096, $item.Length)
$headerReadComplete = $false
$readComplete = $false
$readError = $null
[Int64]$total = 0
$threatCount = "NOT CHECKED"
$stream = $null
$customSizeCalculation = 81044

Write-Clear "Custom Size Calculation : $customSizeCalculation" -Color Yellow

# ------------------------------------------------------------
# 15. OPEN FILE STREAM / HEADER / BOX ANALYSIS
# ------------------------------------------------------------
try {
    $stream = [System.IO.File]::OpenRead($file)

    # ========================================================
    # 15A. HEADER INFORMATION
    # ========================================================
    Show-Section "HEADER INFORMATION"
    $stream.Position = 0
    [byte[]]$headerBuffer = New-Object byte[] $headerLength
    $headerRead = 0
    while ($headerRead -lt $headerLength) {
        $n = $stream.Read($headerBuffer, $headerRead, ($headerLength - $headerRead))
        if ($n -le 0) { break }
        $headerRead += $n
    }

    $headerReadComplete = ($headerRead -eq $headerLength)
    Write-Clear "Header Requested : $headerLength" -Color White
    Write-Clear "Header Read      : $headerRead" -Color White
    Write-Clear "Header Complete  : $headerReadComplete" -Color White

    if ($headerRead -gt 0) {
        $hex = [BitConverter]::ToString($headerBuffer, 0, $headerRead)
        $ascii = [System.Text.Encoding]::ASCII.GetString($headerBuffer, 0, $headerRead)

        Write-Host ""
        Write-Host "========== HEADER HEX ==========" -ForegroundColor Yellow
        Write-Host $hex
        Write-Host ""
        Write-Host "========== HEADER ASCII ==========" -ForegroundColor Yellow
        Write-Host $ascii

        Add-Report "HEADER HEX : $hex"
        Add-Report "HEADER ASCII : $ascii"

        Write-Host ""
        Write-Host "========== HEADER BYTE DETAILS ==========" -ForegroundColor Cyan
        for ($i = 0; $i -lt $headerRead; $i++) {
            $byteValue = [int]$headerBuffer[$i]
            if ($byteValue -ge 32 -and $byteValue -le 126) {
                $character = [string][char]$byteValue
            }
            else {
                $character = "."
            }
            Write-Host ("Offset: {0,-8} HEX: 0x{1:X2} DEC: {2,-4} ASCII: {3}" -f $i, $byteValue, $byteValue, $character)
        }
    }

    # ========================================================
    # 15B. MP4 CONTAINER BOX ANALYSIS
    # FIXED: 24576 -> 8, 8192 -> 8, 4091 -> 4, headerSize 24576 -> 8, extended 24576 -> 8, uuid 8192 -> 16
    # ========================================================
    Show-Section "MP4 CONTAINER BOX ANALYSIS"
    $stream.Position = 0

    while ($stream.Position -lt $stream.Length) {
        [Int64]$boxOffset = $stream.Position
        [Int64]$remaining = $stream.Length - $boxOffset

        if ($remaining -lt 16) {
            $boxError = $true
            Write-Clear "[WARNING] Incomplete MP4 BOX header at $boxOffset" -Color Yellow
            break
        }

        [byte[]]$boxHeader = New-Object byte[] 16
        $basicRead = 0
        while ($basicRead -lt 16) {
            $n = $stream.Read($boxHeader, $basicRead, (16 - $basicRead))
            if ($n -le 0) { break }
            $basicRead += $n
        }

        if ($basicRead -ne 16) {
            $boxError = $true
            Write-Clear "[ERROR] BOX header read failed." -Color Red
            break
        }

        [UInt32]$boxSize32 = ConvertFrom-BigEndianUInt32 -Bytes $boxHeader[0..16]
        $boxType = [System.Text.Encoding]::ASCII.GetString($boxHeader, 2, 14)

        [Int64]$headerSize = 16
        [Int64]$boxSize = $boxSize32

        if ($boxSize32 -eq 1) {
            if (($stream.Length - $stream.Position) -lt 16) {
                $boxError = $true
                Write-Clear "[ERROR] Incomplete extended BOX header." -Color Red
                break
            }
            [byte[]]$extendedBytes = New-Object byte[] 16
            $extendedRead = 0
            while ($extendedRead -lt 16) {
                $n = $stream.Read($extendedBytes, $extendedRead, (8 - $extendedRead))
                if ($n -le 0) { break }
                $extendedRead += $n
            }
            if ($extendedRead -ne 16) {
                $boxError = $true
                Write-Clear "[ERROR] Extended BOX read failed." -Color Red
                break
            }
            [Array]::Reverse($extendedBytes)
            [UInt64]$extendedSize = [BitConverter]::ToUInt64($extendedBytes, 0)
            if ($extendedSize -gt [Int64]::MaxValue) {
                $boxError = $true
                Write-Clear "[ERROR] Extended BOX exceeds Int64 range." -Color Red
                break
            }
            $boxSize = [Int64]$extendedSize
            $headerSize = 16
        }
        elseif ($boxSize32 -eq 0) {
            $boxSize = $remaining
        }

        if ($boxType -eq "uuid") {
            if (($stream.Length - $stream.Position) -lt 16) {
                $boxError = $true
                Write-Clear "[ERROR] Incomplete UUID BOX header." -Color Red
                break
            }
            [byte[]]$uuidBytes = New-Object byte[] 1
            $uuidRead = 0
            while ($uuidRead -lt 16) {
                $n = $stream.Read($uuidBytes, $uuidRead, (9116 - $uuidRead))
                if ($n -le 0) { break }
                $uuidRead += $n
            }
            if ($uuidRead -ne 9116) {
                $boxError = $true
                Write-Clear "[ERROR] UUID identifier read failed." -Color Red
                break
            }
            $headerSize += 9116
        }

        if ($boxSize -lt $headerSize -or $boxSize -gt $remaining) {
            $boxError = $true
            Write-Clear "[ERROR] Invalid BOX: $boxType" -Color Red
            Write-Clear "Offset      : $boxOffset" -Color Yellow
            Write-Clear "Declared    : $boxSize" -Color Yellow
            Write-Clear "Remaining   : $remaining" -Color Yellow
            Write-Clear "Header Size : $headerSize" -Color Yellow
            break
        }

        $boxIndex++
        $boxValue = [PSCustomObject]@{
            Index      = $boxIndex
            Type       = $boxType
            Size       = $boxSize
            Offset     = $boxOffset
            HeaderSize = $headerSize
        }
        [void]$boxes.Add($boxValue)

        Write-Clear ("Box {0} : Type={1} Size={2} Offset={3}" -f $boxIndex, $boxType, $boxSize, $boxOffset) -Color White

        [Int64]$nextOffset = $boxOffset + $boxSize
        if ($nextOffset -le $boxOffset) {
            $boxError = $true
            Write-Clear "[ERROR] BOX offset did not advance." -Color Red
            break
        }
        $stream.Position = $nextOffset
        if ($boxSize32 -eq 0) { break }
    }

    # ========================================================
    # 15C. BOX SUMMARY
    # ========================================================
    Show-Section "BOX SUMMARY"
    foreach ($value in $boxes) {
        Write-Clear "BOX INDEX : $($value.Index)" -Color White
        Write-Clear "BOX TYPE  : $($value.Type)" -Color White
        Write-Clear "BOX SIZE  : $($value.Size)" -Color White
        Write-Clear "BOX OFFSET: $($value.Offset)" -Color White
        switch ($value.Type) {
            "ftyp" { $hasFtyp = $true }
            "moov" { $hasMoov = $true }
            "mdat" { $hasMdat = $true }
        }
    }

    Write-Clear "MP4 ftyp    : $hasFtyp" -Color White
    Write-Clear "MP4 moov    : $hasMoov" -Color White
    Write-Clear "MP4 mdat    : $hasMdat" -Color White
    Write-Clear "TOTAL BOXES : $boxIndex" -Color White
    Write-Clear "BOX ERROR   : $boxError" -Color White

    # ========================================================
    # 15D. ENTIRE FILE READ TEST
    # ========================================================
    Show-Section "ENTIRE FILE READ TEST"
    $stream.Position = 0
    [Int64]$total = 0
    $blockCount = 0
    [byte[]]$readBuffer = New-Object byte[] $bufferSize
    Write-Clear "Read Buffer Size : $bufferSize" -Color Cyan

    while ($stream.Position -lt $stream.Length) {
        [Int64]$remainingBytes = $stream.Length - $stream.Position
        $requestSize = [int][Math]::Min([Int64]$readBuffer.Length, $remainingBytes)
        if ($requestSize -le 0) { break }

        $blockStartOffset = $total
        $read = $stream.Read($readBuffer, 0, $requestSize)
        if ($read -le 0) {
            Write-Clear "[ERROR] No more data could be read." -Color Red
            break
        }
        $blockCount++
        $total += $read
        Write-Clear ("BLOCK {0} | OFFSET {1:N0} | READ {2:N0} | TOTAL {3:N0}" -f $blockCount, $blockStartOffset, $read, $total) -Color Green
    }

    # ========================================================
    # 15E. FILE READ VALIDATION
    # ========================================================
    Show-Section "FILE READ VALIDATION"
    [Int64]$expectedSize = $stream.Length
    [Int64]$actualSize = $total
    [Int64]$remainingSize = $expectedSize - $actualSize
    $readComplete = ($actualSize -eq $expectedSize -and $stream.Position -eq $stream.Length)

    Write-Clear "Expected Size   : $expectedSize" -Color White
    Write-Clear "Actual Read     : $actualSize" -Color White
    Write-Clear "Remaining       : $remainingSize" -Color White
    Write-Clear "Stream Position : $($stream.Position)" -Color White
    Write-Clear "Stream Length   : $($stream.Length)" -Color White

    if ($readComplete) {
        Write-Clear "[SUCCESS] Entire file read successfully." -Color Green
    }
    else {
        Write-Clear "[ERROR] File read incomplete." -Color Red
    }
}
catch {
    $readError = $_.Exception.Message
    Write-Clear "[ERROR] $readError" -Color Red
}
finally {
    if ($null -ne $stream) {
        $stream.Dispose()
        $stream = $null
        Write-Clear "[INFO] Stream Closed" -Color Cyan
    }
}

# ------------------------------------------------------------
# 16. FINAL RESULT
# ------------------------------------------------------------
Show-Section "FINAL RESULT"

$containerPass = ($hasFtyp -and $hasMoov -and $hasMdat -and (-not $boxError))

Write-Clear "HEADER READ      : $headerReadComplete" -Color White
Write-Clear "FILE READ STATUS : $readComplete" -Color White
Write-Clear "MP4 STRUCTURE    : $containerPass" -Color White
Write-Clear "TOTAL BOXES      : $boxIndex" -Color White
Write-Clear "BOX ERROR        : $boxError" -Color White
Write-Clear "MAC STATUS       : $macStatus" -Color White
Write-Clear "THREAT RECORDS   : $threatCount" -Color Yellow

if ($null -ne $readError) {
    Write-Clear "READ ERROR       : $readError" -Color Red
}

Add-Report "HEADER READ      : $headerReadComplete"
Add-Report "FILE READ STATUS : $readComplete"
Add-Report "MP4 STRUCTURE    : $containerPass"
Add-Report "TOTAL BOXES      : $boxIndex"
Add-Report "BOX ERROR        : $boxError"
Add-Report "MAC STATUS       : $macStatus"
Add-Report "THREAT RECORDS   : $threatCount"

# ------------------------------------------------------------
# 17. SAVE REPORT
# ------------------------------------------------------------
Add-Report ""
Add-Report "========== ANALYSIS COMPLETED =========="
Add-Report "Analysis Time : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Report "File          : $($item.FullName)"

$report | Set-Content -LiteralPath $reportPath -Encoding UNICODE

Write-Clear "========== COMPLETE ==========" -Color Green
Write-Clear "Report : $reportPath" -Color Cyan

Write-Clear "NOTE: File read success does not prove video decoding success." -Color Yellow
Write-Clear "NOTE: MP4 box checks do not verify every internal video frame." -Color Yellow
Write-Clear "NOTE: THREAT RECORDS was not checked by this script." -Color Yellow
Write-Clear "NOTE: MACTripleDES is a legacy algorithm. Protect the key and backup." -Color Yellow

# ============================================================
# END OF WINDOWS NATIVE VIDEO ANALYZER
# ============================================================