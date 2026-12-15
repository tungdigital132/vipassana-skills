# sati-context installer: install | update | uninstall, project level only. MIT license (see LICENSE).
# Kept ASCII only so Windows PowerShell 5.1 reads it the same way on every code page.
param(
    [Parameter(Position = 0)][string]$Action,
    [string]$ProjectPath,
    [string]$Source
)
$ErrorActionPreference = 'Stop'
$Package = 'sati-context'
$ManifestRel = '.claude/installations/manifest'
$Allowed = @('.claude/skills/sati-context/', '.claude/principles/bat-chanh-dao/')

function Stop-Install([string]$Message) { throw [System.InvalidOperationException]::new($Message) }

# CR bytes are ignored so a git autocrlf checkout is not reported as a user edit.
function Get-ByteHash([byte[]]$Bytes) {
    $clean = New-Object System.IO.MemoryStream
    foreach ($b in $Bytes) { if ($b -ne 13) { $clean.WriteByte($b) } }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    ([BitConverter]::ToString($sha.ComputeHash($clean.ToArray())) -replace '-', '').ToLower()
}

# Refuses paths outside the two package folders and any link on the way to them.
function Resolve-Target([string]$Rel) {
    $ok = ($Rel -eq $ManifestRel) -or (@($Allowed | Where-Object { $Rel.StartsWith($_) }).Count -gt 0)
    if (-not $ok -or $Rel -match '(^|/)\.\.(/|$)|\\|:') { Stop-Install "Refused path: $Rel" }
    $path = $Root
    foreach ($part in $Rel.Split('/')) {
        $path = Join-Path $path $part
        if (Test-Path -LiteralPath $path) {
            $item = Get-Item -LiteralPath $path -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { Stop-Install "Refused: $path is a link to another place" }
        }
    }
    $path
}

function Get-DiskHash([string]$Rel) {
    $path = Resolve-Target $Rel
    if (Test-Path -LiteralPath $path -PathType Container) { Stop-Install "Conflict: $Rel is a folder" }
    if (Test-Path -LiteralPath $path) { Get-ByteHash ([IO.File]::ReadAllBytes($path)) }
}

function Get-Difference([string]$Rel, [byte[]]$New) {
    $old = @([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes((Resolve-Target $Rel))) -split "`r?`n")
    if ($null -eq $New) { return "$Rel : edited since it was installed" }
    $next = @([Text.Encoding]::UTF8.GetString($New) -split "`r?`n")
    $i = 0
    while ($i -lt $old.Count -and $i -lt $next.Count -and $old[$i] -ceq $next[$i]) { $i++ }
    "$Rel : first difference at line $($i + 1)`n    yours:   $($old[$i])`n    package: $($next[$i])"
}

# Temp file plus replace, so a file is never left half written.
function Write-Atomic([string]$Rel, [byte[]]$Bytes) {
    $path = Resolve-Target $Rel
    $temp = "$path.sati-tmp"
    try {
        [IO.File]::WriteAllBytes($temp, $Bytes)
        if (Test-Path -LiteralPath $path) { [IO.File]::Replace($temp, $path, [NullString]::Value) } else { [IO.File]::Move($temp, $path) }
    }
    finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force } }
}

function New-Folder([string]$Rel, $Manifest) {
    $parts = $Rel.Split('/')
    for ($n = 1; $n -lt $parts.Count; $n++) {
        $dir = $parts[0..($n - 1)] -join '/'
        $full = Join-Path $Root $dir
        if (-not (Test-Path -LiteralPath $full)) {
            [void][IO.Directory]::CreateDirectory($full)
            if ($Manifest.createdDirs -notcontains $dir) { $Manifest.createdDirs += $dir }
        }
    }
}

function Read-Manifest {
    $path = Resolve-Target $ManifestRel
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { $raw = [IO.File]::ReadAllText($path) | ConvertFrom-Json } catch { Stop-Install "Manifest is damaged: $ManifestRel. Nothing changed." }
    if ($raw.format -ne 1) { Stop-Install "Manifest format '$($raw.format)' is not supported. Nothing changed." }
    $packages = @{}
    foreach ($p in $raw.packages.PSObject.Properties) {
        if (-not $p.Value.version -or $null -eq $p.Value.files) { Stop-Install "Manifest is damaged: $ManifestRel. Nothing changed." }
        $packages[$p.Name] = @{ version = $p.Value.version; requires = @($p.Value.requires | Where-Object { $_ }); files = @($p.Value.files) }
    }
    @{ format = 1; state = $raw.state; createdDirs = @($raw.createdDirs | Where-Object { $_ }); packages = $packages }
}

function Save-Manifest($Manifest, [string]$State) {
    $Manifest.state = $State
    New-Folder $ManifestRel $Manifest
    $json = ConvertTo-Sorted $Manifest | ConvertTo-Json -Depth 8
    Write-Atomic $ManifestRel ([Text.Encoding]::UTF8.GetBytes($json))
}

# Hashtable order varies between runs; sorted keys keep an unchanged manifest byte-identical.
function ConvertTo-Sorted($Value) {
    if ($Value -is [hashtable]) {
        $sorted = [ordered]@{}
        foreach ($key in @($Value.Keys | Sort-Object)) { $sorted[$key] = ConvertTo-Sorted $Value[$key] }
        return $sorted
    }
    if ($Value -is [array]) { return , @($Value | ForEach-Object { ConvertTo-Sorted $_ }) }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $table = @{}
        foreach ($p in $Value.PSObject.Properties) { $table[$p.Name] = $p.Value }
        return ConvertTo-Sorted $table
    }
    $Value
}

# Reads every source file into memory and verifies it before the project is touched.
function Read-Source {
    $index = Join-Path $Source 'packages.json'
    if (-not (Test-Path -LiteralPath $index)) { Stop-Install "No packages.json in source: $Source" }
    $data = [IO.File]::ReadAllText($index) | ConvertFrom-Json
    $packages = @()
    foreach ($p in $data.packages) {
        $files = @()
        foreach ($f in $p.files) {
            if ($f.source -match '(^|/)\.\.(/|$)|\\|:') { Stop-Install "Refused source path: $($f.source)" }
            [void](Resolve-Target $f.target)
            $bytes = [IO.File]::ReadAllBytes((Join-Path $Source $f.source))
            if ((Get-ByteHash $bytes) -ne $f.sha256) { Stop-Install "Checksum mismatch in source: $($f.source). Nothing changed." }
            $files += @{ target = $f.target; sha256 = $f.sha256; bytes = $bytes }
        }
        $requires = @($p.requires | Where-Object { $_ })
        $packages += @{ id = $p.id; version = $p.version; requires = $requires; files = $files }
    }
    $packages
}

# sati-context installer actions, dot-sourced by sati-context.ps1. MIT license (see LICENSE).

# Plans every file first; any conflict stops the action before a single write.
function Install-Package {
    $packages = @(Read-Source)
    $manifest = Read-Manifest
    $installed = $null
    if ($manifest) { $installed = $manifest.packages[$Package] }
    $target = ($packages | Where-Object { $_.id -eq $Package }).version
    if ($Action -eq 'update' -and -not $installed) { Stop-Install "$Package is not installed here (no manifest entry). Use install." }
    if ($Action -eq 'install' -and $installed -and $installed.version -ne $target) { Stop-Install "Version $($installed.version) is installed, source is $target. Use update." }
    if ($Action -eq 'update' -and [version]$target -lt [version]$installed.version) { Stop-Install "Source $target is older than installed $($installed.version)." }
    if (-not $manifest) { $manifest = @{ format = 1; state = 'complete'; createdDirs = @(); packages = @{} } }

    $writes = @(); $deletes = @(); $conflicts = @(); $records = @{}
    foreach ($p in $packages) {
        $old = $manifest.packages[$p.id]
        foreach ($other in $manifest.packages.Keys) {
            foreach ($r in $manifest.packages[$other].requires) {
                if ($other -ne $Package -and $r.id -eq $p.id -and $r.version -ne $p.version) { $conflicts += "$($p.id) $($p.version) : package $other needs $($r.version)" }
            }
        }
        $files = @()
        foreach ($f in $p.files) {
            $rec = $null
            if ($old) { $rec = $old.files | Where-Object { $_.path -eq $f.target } }
            $disk = Get-DiskHash $f.target
            $owned = $true
            $hashes = @($f.sha256)
            if ($null -eq $disk) { $writes += $f }
            elseif ($disk -eq $f.sha256) { $owned = [bool]($rec -and $rec.owned) }
            elseif ($rec -and $rec.owned -and @($rec.sha256) -contains $disk) { $writes += $f; $hashes = @($disk, $f.sha256) }
            else { $conflicts += Get-Difference $f.target $f.bytes }
            $files += @{ path = $f.target; sha256 = $hashes; owned = $owned }
        }
        if ($old) {
            foreach ($rec in $old.files) {
                if (@($p.files | ForEach-Object { $_.target }) -contains $rec.path -or -not $rec.owned) { continue }
                $disk = Get-DiskHash $rec.path
                if ($null -eq $disk) { continue }
                if (@($rec.sha256) -contains $disk) { $deletes += $rec.path; $files += @{ path = $rec.path; sha256 = @($rec.sha256); owned = $true } }
                else { $conflicts += Get-Difference $rec.path $null }
            }
        }
        $records[$p.id] = @{ version = $p.version; requires = @($p.requires); files = $files }
    }
    if ($conflicts) { Stop-Install ("conflict, nothing changed:`n  " + ($conflicts -join "`n  ")) }

    foreach ($id in $records.Keys) { $manifest.packages[$id] = $records[$id] }
    Save-Manifest $manifest 'pending'
    # SKILL.md last, so the command does not appear half installed.
    foreach ($f in @($writes | Sort-Object { $_.target -like '*/SKILL.md' })) {
        New-Folder $f.target $manifest
        Write-Atomic $f.target $f.bytes
    }
    foreach ($rel in $deletes) { Remove-Item -LiteralPath (Resolve-Target $rel) -Force }
    foreach ($p in $packages) {
        foreach ($f in $p.files) { if ((Get-DiskHash $f.target) -ne $f.sha256) { Stop-Install "Verification failed: $($f.target). Run the same command again." } }
        $manifest.packages[$p.id].files = @($manifest.packages[$p.id].files | Where-Object { $deletes -notcontains $_.path } |
            ForEach-Object { @{ path = $_.path; sha256 = @(@($_.sha256)[-1]); owned = $_.owned } })
    }
    Save-Manifest $manifest 'complete'
    Write-Output "OK ($Action): $Package $target; written $($writes.Count), removed $($deletes.Count)."
}

# Deletes only owned files whose content still matches; anything doubtful stays.
function Remove-Owned($Record) {
    $kept = @()
    foreach ($rec in @($Record.files | Sort-Object { $_.path -notlike '*/SKILL.md' })) {
        $disk = Get-DiskHash $rec.path
        if ($null -eq $disk) { continue }
        if ($rec.owned -and @($rec.sha256) -contains $disk) { Remove-Item -LiteralPath (Resolve-Target $rec.path) -Force }
        else { $kept += $rec.path }
    }
    $kept
}

function Uninstall-Package {
    $manifest = Read-Manifest
    if (-not $manifest) {
        if (Test-Path -LiteralPath (Join-Path $Root '.claude/skills/sati-context')) { Stop-Install "No manifest, so ownership is unknown. Nothing changed. Run install with the same version to rebuild it." }
        Write-Output 'OK (uninstall): nothing installed, nothing changed.'
        return
    }
    Save-Manifest $manifest 'pending'
    $kept = @()
    $skillKept = $false
    $skill = $manifest.packages[$Package]
    if ($skill) {
        $kept += @(Remove-Owned $skill)
        $skillKept = @($kept | Where-Object { $_ -like '*/SKILL.md' }).Count -gt 0
        $manifest.packages.Remove($Package)
    }
    elseif (Test-Path -LiteralPath (Join-Path $Root '.claude/skills/sati-context/SKILL.md')) { $skillKept = $true }
    $needed = @($manifest.packages.Values | ForEach-Object { $_.requires } | ForEach-Object { $_.id })
    foreach ($id in @($manifest.packages.Keys)) {
        if ($needed -contains $id -or $id -ne 'bat-chanh-dao') { continue }
        if ($skillKept) { $kept += @($manifest.packages[$id].files | ForEach-Object { $_.path }) }
        else { $kept += @(Remove-Owned $manifest.packages[$id]); $manifest.packages.Remove($id) }
    }
    if ($manifest.packages.Count) { Save-Manifest $manifest 'complete' }
    else { Remove-Item -LiteralPath (Resolve-Target $ManifestRel) -Force }
    foreach ($dir in @($manifest.createdDirs | Sort-Object Length -Descending)) {
        if ($dir -notmatch '^\.claude(/[^/.][^/]*)*$') { continue }
        $full = Join-Path $Root $dir
        if ((Test-Path -LiteralPath $full) -and -not @(Get-ChildItem -LiteralPath $full -Force).Count) { Remove-Item -LiteralPath $full -Force }
    }
    Write-Output "OK (uninstall): $Package removed."
    foreach ($path in $kept) { Write-Output "  kept: $path" }
}

try {
    if (@('install', 'update', 'uninstall') -notcontains $Action) { Stop-Install 'Usage: sati-context.ps1 install|update|uninstall -ProjectPath <folder> [-Source <repository folder>]' }
    if (-not $ProjectPath) { Stop-Install '-ProjectPath is required.' }
    if (-not (Test-Path -LiteralPath $ProjectPath -PathType Container)) { Stop-Install "ProjectPath does not exist: $ProjectPath" }
    $Root = (Get-Item -LiteralPath $ProjectPath -Force).FullName
    if (-not $Source) { $Source = Split-Path -Parent $PSScriptRoot }
    if ($Action -eq 'uninstall') { Uninstall-Package } else { Install-Package }
    exit 0
}
catch {
    Write-Output "STOPPED ($Action): $($_.Exception.Message)"
    exit 1
}
