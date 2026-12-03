param(
    [Parameter(Mandatory = $true)][int]$GamePid,
    [Parameter(Mandatory = $true)][string]$Executable,
    [Parameter(Mandatory = $true)][string]$Package,
    [Parameter(Mandatory = $true)][string]$Staged,
    [Parameter(Mandatory = $true)][string]$ExpectedHash
)

$ErrorActionPreference = 'Stop'
try {
    $gameProcess = Get-Process -Id $GamePid -ErrorAction SilentlyContinue
    if ($gameProcess) { Wait-Process -Id $GamePid -Timeout 30 }
    $inputStream = [System.IO.File]::OpenRead($Staged)
    $hasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        $actualHash = [BitConverter]::ToString($hasher.ComputeHash($inputStream)).Replace('-', '').ToLowerInvariant()
    } finally {
        $inputStream.Dispose()
        $hasher.Dispose()
    }
    if ($actualHash -ne $ExpectedHash) {
        throw 'The downloaded update failed its integrity check.'
    }
    # File.Replace performs the swap on one volume and retains the previous package.
    $backup = $Package + '.previous'
    [System.IO.File]::Replace($Staged, $Package, $backup, $true)
    Start-Process -FilePath $Executable -WorkingDirectory ([System.IO.Path]::GetDirectoryName($Executable))
} catch {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show("Could not apply the update: $($_.Exception.Message)`n`nPlease start Funny Steps again.", 'Funny Steps update') | Out-Null
} finally {
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
}
