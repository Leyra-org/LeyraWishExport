# LeyraWishExport v1.0.0
# Originally created for Leyra.org
# Exports your own Genshin wish history to Leyra-Wish-History_<UID>_<date>.json.
# Connects to HoYoverse only. The URL and authkey are not saved.
$ErrorActionPreference = 'Stop'

# Never show raw errors, they could contain private details
trap {
    Write-Host ""
    Write-Host "  Export failed unexpectedly. Please try again." -ForegroundColor Red
    exit 1
}

# Special characters as codes so Windows PowerShell does not garble them
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$star = [char]0x2726
$arrow = [char]0x2192
$check = [char]0x2713
$side = [char]0x2551
$line = [string][char]0x2550 * 38
$rule = '  ' + ([string][char]0x2500 * 36)

$dot = [char]0x00B7
$dash = [char]0x2013
try { $Host.UI.RawUI.WindowTitle = 'Leyra Wish Export' } catch {}

function Write-Frame([string[]]$lines) {
    $w = 38
    Write-Host "$([char]0x2554)$line$([char]0x2557)" -ForegroundColor Magenta
    foreach ($t in $lines) {
        $left = [int][math]::Floor(($w - $t.Length) / 2)
        $text = ((' ' * $left) + $t).PadRight($w)
        Write-Host "$side$text$side" -ForegroundColor Magenta
    }
    Write-Host "$([char]0x255A)$line$([char]0x255D)" -ForegroundColor Magenta
}

Write-Host ""
Write-Frame @("$star   L E Y R A   $star", 'WISH HISTORY EXPORT  v1.0.0')
Write-Host ""

# Remember which links were already checked, so the server is not asked twice
$script:rejectedKeys = @{}
$script:okKeys = @{}

function Get-RegionName([string]$r) {
    switch ($r) {
        'os_usa'  { 'America' }
        'os_euro' { 'Europe' }
        'os_asia' { 'Asia' }
        'os_cht'  { 'TW, HK, MO' }
        default   { if ($r) { $r } else { '' } }
    }
}

# Checks one link. Returns the account, $null if rejected, or 'unreachable'
function Test-WishLink($endpoint, $query) {
    $uid = $null
    $region = $null
    foreach ($type in '301', '302', '200', '100', '500') {
        try {
            $res = Invoke-RestMethod -MaximumRedirection 0 -Uri "${endpoint}?$query&gacha_type=$type&page=1&size=1&end_id=0"
        } catch {
            # Do not print the exception, it could contain the URL
            return 'unreachable'
        }
        if ($res.retcode -ne 0) { return $null }
        $region = $res.data.region
        $first = @($res.data.list) | Select-Object -First 1
        if ($first -and $first.uid) { $uid = [string]$first.uid; break }
        Start-Sleep -Milliseconds 300
    }
    return @{ Endpoint = $endpoint; Query = $query; Uid = $uid; Region = $region }
}

# Consistent error message in red
function Show-LeyraError($message, [string[]]$steps) {
    Write-Host ""
    Write-Host "  $([char]0x2717)  $message" -ForegroundColor Red
    Write-Host ""
    foreach ($step in $steps) { Write-Host "  $arrow  $step" -ForegroundColor Red }
    Write-Host ""
}

# Looks for working wish history links in the game files, newest first, one per account
function Find-WishLinks {
    $base = Join-Path $env:USERPROFILE 'AppData\LocalLow\miHoYo'
    $logs = 'Genshin Impact\output_log.txt', ([string]([char]0x539F + [char]0x795E) + '\output_log.txt') |
        ForEach-Object { Join-Path $base $_ } | Where-Object { Test-Path -LiteralPath $_ }
    if (-not $logs) { return @{ Error = 'No game log found.' } }

    $gameData = $null
    foreach ($log in $logs) {
        $m = Select-String -LiteralPath $log -Pattern '[A-Z]:[\\/].+?(GenshinImpact_Data|YuanShen_Data)' | Select-Object -First 1
        if ($m) { $gameData = $m.Matches[0].Value; break }
    }
    if (-not $gameData) { return @{ Error = 'Game folder not found.' } }

    $cache = Get-ChildItem -Path (Join-Path $gameData 'webCaches\*\Cache\Cache_Data\data_2') -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $cache) { return @{ Error = 'Cache not found. Open the Wish History in game.' } }

    # Read the cache directly (read-only, no copy on disk), even while the game has it open
    $stream = $null
    $reader = $null
    try {
        $stream = [IO.File]::Open($cache.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        $reader = New-Object IO.StreamReader($stream)
        $text = $reader.ReadToEnd()
    } catch {
        return @{ Error = 'Could not read the game cache. Close the game and try again.' }
    } finally {
        if ($reader) { $reader.Dispose() }
        if ($stream) { $stream.Dispose() }
    }

    $found = [regex]::Matches($text, 'https://[^\x00\s"]+?getGachaLog[^\x00\s"]*')
    if ($found.Count -eq 0) { return @{ Error = 'No wish history found. Open the Wish History in game and try again.' } }

    # Send the authkey only to these two official servers (global, China), HTTPS only, no redirects
    $allowedHosts = 'public-operation-hk4e-sg.hoyoverse.com', 'public-operation-hk4e.mihoyo.com'
    $seen = @{}
    $accounts = New-Object System.Collections.Generic.List[object]
    $skippedHost = $false
    $checked = 0
    for ($i = $found.Count - 1; $i -ge 0 -and $checked -lt 8; $i--) {
        try { $url = [uri]$found[$i].Value } catch { continue }
        if ($url.Scheme -ne 'https' -or -not $url.IsDefaultPort -or $allowedHosts -notcontains $url.Host) { $skippedHost = $true; continue }

        # Keep existing parameters, replace the paging parameters
        $query = ($url.Query.TrimStart('?') -split '&' |
            Where-Object { $_ -notmatch '^(gacha_type|page|size|end_id|lang)=' }) -join '&'
        # Ask the global server for English names, so the data looks the same for everyone
        if ($url.Host -like '*.hoyoverse.com') { $query += '&lang=en' }
        $key = $query -split '&' | Where-Object { $_ -like 'authkey=*' } | Select-Object -First 1
        if (-not $key -or $seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        if ($script:rejectedKeys.ContainsKey($key)) { continue }

        $endpoint = $url.GetLeftPart([UriPartial]::Path)
        if ($script:okKeys.ContainsKey($key)) {
            $account = $script:okKeys[$key]
        } else {
            $checked++
            $account = Test-WishLink $endpoint $query
            if ($account -is [string]) { return @{ Error = 'Could not reach HoYoverse. Check your internet connection.'; Fatal = $true } }
            if (-not $account) { $script:rejectedKeys[$key] = $true; continue }
            $script:okKeys[$key] = $account
        }

        # One entry per account, the newest link wins
        $known = $false
        foreach ($a in $accounts) { if ($account.Uid -and $a.Uid -eq $account.Uid) { $known = $true } }
        if (-not $known) { $accounts.Add($account) }
    }

    if ($accounts.Count -eq 0) {
        if ($skippedHost) { return @{ Error = 'Unexpected server in wish history link.'; Fatal = $true } }
        return @{ Error = 'Wish history link expired or invalid.' }
    }
    return @{ Accounts = $accounts.ToArray() }
}

# One status line that is rewritten in place
function Write-Live([string]$text, [string]$color) {
    Write-Host ("`r" + $text.PadRight(78)) -NoNewline -ForegroundColor $color
}
function Clear-Live { Write-Host ("`r" + (' ' * 78) + "`r") -NoNewline }

# Waits for Genshin and for the wish history, with a live status.
# A step that is already done (game running, link valid) is skipped.
function Wait-ForWishLink {
    $spin = '|', '/', '-', '\'
    $tick = 0
    $started = Get-Date
    $gameRunning = [bool](Get-Process -Name 'GenshinImpact', 'YuanShen' -ErrorAction SilentlyContinue)
    $waitedForGame = $false

    while ($true) {
        $link = Find-WishLinks
        if (-not $link.Error) { Clear-Live; return $link }
        if ($link.Fatal) { Clear-Live; return $link }
        if (((Get-Date) - $started).TotalMinutes -gt 15) {
            Clear-Live
            return @{ Error = 'Timed out after 15 minutes.'; Fatal = $true }
        }

        # About 3 seconds between checks, the status line keeps moving
        for ($n = 0; $n -lt 30; $n++) {
            $running = [bool](Get-Process -Name 'GenshinImpact', 'YuanShen' -ErrorAction SilentlyContinue)
            if ($running -and -not $gameRunning) {
                $gameRunning = $true
                if ($waitedForGame) { Write-Host ("`r" + ("  $check  Genshin Impact started").PadRight(78)) -ForegroundColor Green }
            }
            if (-not $running) { $gameRunning = $false }

            $frame = $spin[$tick % 4]
            $tick++
            if (-not $gameRunning) {
                $waitedForGame = $true
                Write-Live "  $frame  Waiting for Genshin Impact to start...   (Q = quit)" 'Yellow'
            } elseif ($link.Error -like '*expired*') {
                Write-Live "  $frame  Link expired. Reopen Wish > History in game...   (Q = quit)" 'Yellow'
            } else {
                Write-Live "  $frame  Open the Wish menu and click History in game...   (Q = quit)" 'Yellow'
            }

            try {
                if ([Console]::KeyAvailable -and [Console]::ReadKey($true).Key -eq 'Q') {
                    Clear-Live
                    return @{ Quit = $true }
                }
            } catch {}
            Start-Sleep -Milliseconds 100
        }
    }
}

$link = Wait-ForWishLink
if ($link.Quit) { Write-Host "  Cancelled."; Write-Host ""; return }
if ($link.Error) {
    Show-LeyraError $link.Error @()
    return
}

# More than one account found: let the user choose
$accounts = @($link.Accounts)
$chosen = $accounts[0]
if ($accounts.Count -gt 1) {
    Write-Host "  Multiple accounts found. Which one do you want to export?" -ForegroundColor Magenta
    Write-Host ""
    for ($n = 0; $n -lt $accounts.Count; $n++) {
        $shownUid = if ($accounts[$n].Uid) { 'UID ' + $accounts[$n].Uid } else { 'unknown account' }
        Write-Host ("     [{0}]  {1}  {2}" -f ($n + 1), $shownUid, (Get-RegionName $accounts[$n].Region))
    }
    Write-Host ""
    while ($true) {
        $answer = Read-Host "  Type a number (or Q to quit)"
        if ($answer -eq 'q') { Write-Host "  Cancelled."; Write-Host ""; return }
        $num = 0
        if ([int]::TryParse($answer, [ref]$num) -and $num -ge 1 -and $num -le $accounts.Count) { $chosen = $accounts[$num - 1]; break }
    }
    Write-Host ""
}
$endpoint = $chosen.Endpoint
$query = $chosen.Query

$wishes = New-Object System.Collections.Generic.List[object]
$region = if ($endpoint -match 'mihoyo\.com') { 'China' } else { 'Global' }
$sw = [Diagnostics.Stopwatch]::StartNew()
Write-Host "  $check  " -ForegroundColor Green -NoNewline
Write-Host "Wish history found  $dot  $region"
Write-Host "     Loading your wishes. Please wait until all banners are done, do not close this window." -ForegroundColor Yellow
Write-Host ""
Write-Host ("     {0,-17}{1,6}{2,7}" -f 'BANNER', 'WISHES', "5$star") -ForegroundColor Magenta
Write-Host $rule -ForegroundColor DarkGray
$banners = [ordered]@{ '301' = 'Character Event'; '302' = 'Weapon Event'; '500' = 'Chronicled'; '200' = 'Standard'; '100' = 'Beginner' }
foreach ($type in $banners.Keys) {
    $before = $wishes.Count
    $endId = '0'
    $page = 1
    do {
        try {
            $res = Invoke-RestMethod -MaximumRedirection 0 -Uri "${endpoint}?$query&gacha_type=$type&page=$page&size=20&end_id=$endId"
        } catch {
            # Do not print the exception, it could contain the URL
            Show-LeyraError 'Download failed.' @('Reopen the Wish History in game and run the export again'); return
        }
        if ($res.retcode -ne 0) { Show-LeyraError 'HoYoverse rejected the request.' @('Reopen the Wish History in game and run the export again'); return }
        $list = @($res.data.list)
        # Live counter on the same line
        Write-Host ("`r  $([char]0x2022)  {0,-17}{1,6}" -f $banners[$type], ($wishes.Count - $before + $list.Count)) -NoNewline -ForegroundColor DarkGray
        foreach ($w in $list) {
            $wishes.Add(($w | Select-Object uid, id, gacha_type, item_id, time, name, item_type, rank_type))
        }
        if ($list.Count -gt 0) { $endId = $list[-1].id; $page++ }
        Start-Sleep -Milliseconds 500
    } while ($list.Count -eq 20)
    $count = $wishes.Count - $before
    $five = @($wishes | Select-Object -Skip $before | Where-Object { $_.rank_type -eq '5' }).Count
    if ($count -eq 0) {
        Write-Host ("`r  $dash  {0,-17}{1,6}{2,7}" -f $banners[$type], 0, $dash) -ForegroundColor DarkGray
    } else {
        Write-Host "`r  $check  " -ForegroundColor Green -NoNewline
        Write-Host ("{0,-17}{1,6}" -f $banners[$type], $count) -NoNewline
        $fiveColor = if ($five -gt 0) { 'Yellow' } else { 'DarkGray' }
        Write-Host ("{0,7}" -f $five) -ForegroundColor $fiveColor
    }
}
Write-Host $rule -ForegroundColor DarkGray

if ($wishes.Count -eq 0) {
    Write-Host ""
    Show-LeyraError 'No wishes found for this account.' @('Open the Wish History of the account you want to export', 'Nothing was saved, your previous file is unchanged')
    return
}

try {
    $downloads = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
} catch {
    $downloads = Join-Path $env:USERPROFILE 'Downloads'
}
# Is the Downloads folder inside OneDrive? Then the files are uploaded to the cloud
$synced = $false
foreach ($root in @($env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial)) {
    if ($root -and $downloads.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { $synced = $true }
}
$folder = Join-Path $downloads 'Leyra'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
$uid = [string]$wishes[0].uid
if ($uid -notmatch '^\d+$') { $uid = 'unknown' }
# One file per account and day. A second export on the same day replaces the first
$stamp = Get-Date -Format 'yyyy-MM-dd'
$out = Join-Path $folder "Leyra-Wish-History_${uid}_$stamp.json"
$json = ConvertTo-Json -InputObject ([ordered]@{ uid = $uid; wishes = $wishes.ToArray() }) -Depth 4
[IO.File]::WriteAllText($out, $json, (New-Object Text.UTF8Encoding $false))
$r5 = @($wishes | Where-Object { $_.rank_type -eq '5' }).Count
$r4 = @($wishes | Where-Object { $_.rank_type -eq '4' }).Count
$r3 = @($wishes | Where-Object { $_.rank_type -eq '3' }).Count
$sorted = @($wishes | Sort-Object time)
$first = ([string]$sorted[0].time).Substring(0, 10)
$last = ([string]$sorted[-1].time).Substring(0, 10)
$seconds = [int][math]::Round($sw.Elapsed.TotalSeconds)

Write-Host ""
Write-Host "  $star  $($wishes.Count) WISHES EXPORTED" -ForegroundColor Magenta
Write-Host "     5$star " -ForegroundColor Yellow -NoNewline
Write-Host "$r5   " -NoNewline
Write-Host "4$star " -ForegroundColor Magenta -NoNewline
Write-Host "$r4   " -NoNewline
Write-Host "3$star " -ForegroundColor Cyan -NoNewline
Write-Host "$r3"
Write-Host "     $first $arrow $last  $dot  ${seconds}s  $dot  UID $uid" -ForegroundColor DarkGray
Write-Host ""
Write-Host "  SAVED TO" -ForegroundColor Magenta
Write-Host "     $out" -ForegroundColor White
if ($synced) {
    Write-Host "     ! Folder is synced with OneDrive. Your UID and wishes may be uploaded to the cloud." -ForegroundColor Yellow
}
Write-Host ""
Write-Host "  NEXT STEP" -ForegroundColor Magenta
Write-Host "     $arrow  Open Leyra.org $arrow Wish Counter $arrow Import"
Write-Host "     $arrow  Select the file shown above"
Write-Host ""
Write-Host "  Nothing was sent to Leyra. Your file stays on this PC" -ForegroundColor DarkGray
Write-Host "  unless you or a sync service upload it." -ForegroundColor DarkGray
Write-Host ""
Write-Frame @('E X P O R T   C O M P L E T E')
Write-Host ""
Start-Process explorer.exe -ArgumentList "/select,`"$out`""
