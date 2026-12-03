param(
    [string]$Godot = "$env:TEMP/godot-test/Godot_v4.4.1-stable_win64_console.exe",
    [string]$Server = '',
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$localConfig = Join-Path $PSScriptRoot 'local.json'
if ($Server -eq '' -and (Test-Path -LiteralPath $localConfig)) {
    $Server = (Get-Content -LiteralPath $localConfig -Raw | ConvertFrom-Json).server
}
if ([string]::IsNullOrWhiteSpace($Server)) { throw 'Set -Server or configure deploy/local.json; see README.md.' }
$package = Join-Path $project 'build/Funny Steps.pck'
$projectFile = Join-Path $project 'project.godot'
if (-not (Test-Path -LiteralPath $Godot)) { throw 'Specify the Godot 4.4.1 console executable with -Godot.' }
$projectText = [System.IO.File]::ReadAllText($projectFile)
$versionPattern = '(?m)^config/version="(\d+)\.(\d+)\.(\d+)"\r?$'
$versionMatch = [regex]::Match($projectText, $versionPattern)
if (-not $versionMatch.Success) { throw 'Expected a numeric config/version in project.godot.' }
if ($Version -eq '') {
    $Version = '{0}.{1}.{2}' -f $versionMatch.Groups[1].Value, $versionMatch.Groups[2].Value, ([int]$versionMatch.Groups[3].Value + 1)
}
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'Version must have the form major.minor.patch.' }
$updatedProject = [regex]::new($versionPattern).Replace($projectText, "config/version=`"$Version`"", 1)
[System.IO.File]::WriteAllText($projectFile, $updatedProject, [System.Text.UTF8Encoding]::new($false))
& $Godot --headless --path $project --export-pack 'Windows Desktop' $package
if ($LASTEXITCODE -ne 0) { throw 'Game package export failed.' }
if (-not (Test-Path -LiteralPath $package)) { throw 'Game package not found.' }
$inputStream = [System.IO.File]::OpenRead($package)
$hasher = [System.Security.Cryptography.SHA256]::Create()
try {
    $hash = [BitConverter]::ToString($hasher.ComputeHash($inputStream)).Replace('-', '').ToLowerInvariant()
} finally {
    $inputStream.Dispose()
    $hasher.Dispose()
}
if ($hash -notmatch '^[0-9a-f]{64}$') { throw 'Invalid package digest.' }
$size = (Get-Item -LiteralPath $package).Length
if ($size -le 0 -or $size -gt 128MB) { throw 'Game package is empty or exceeds the updater limit.' }
$taskManifest = Join-Path $env:TEMP ("funny-steps-manifest-$PID.json")
$manifest = @{ sha256 = $hash; size = $size; version = $Version } | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText($taskManifest, $manifest, [System.Text.UTF8Encoding]::new($false))
try {
    $remoteStage = "/opt/funny-steps/releases/.package-$hash-$PID"
    $remoteManifest = "/opt/funny-steps/releases/.manifest-$PID"
    & scp $package "${Server}:$remoteStage"
    if ($LASTEXITCODE -ne 0) { throw 'Package upload failed.' }
    & ssh -o BatchMode=yes $Server "echo '$hash  $remoteStage' | sha256sum -c - && chmod 644 $remoteStage && mv -f $remoteStage /opt/funny-steps/releases/$hash.pck"
    if ($LASTEXITCODE -ne 0) { throw 'Package publication failed.' }
    & scp $taskManifest "${Server}:$remoteManifest"
    if ($LASTEXITCODE -ne 0) { throw 'Manifest upload failed.' }
    & ssh -o BatchMode=yes $Server "chmod 644 $remoteManifest && mv -f $remoteManifest /opt/funny-steps/releases/manifest.json"
    if ($LASTEXITCODE -ne 0) { throw 'Manifest publication failed.' }
    & scp (Join-Path $PSScriptRoot 'prune_updates.py') "${Server}:/opt/funny-steps/prune_updates.py"
    if ($LASTEXITCODE -ne 0) { throw 'Could not upload release cleanup script.' }
    & ssh -o BatchMode=yes $Server 'python3 /opt/funny-steps/prune_updates.py'
    if ($LASTEXITCODE -ne 0) { throw 'Release published, but old release cleanup failed.' }
    Write-Host "Published version $Version, $hash ($size bytes)."
} finally {
    Remove-Item -LiteralPath $taskManifest -Force -ErrorAction SilentlyContinue
}
