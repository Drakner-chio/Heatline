# Heatline uploader for the Heatline Discord bot.
# Watches the Heatline SavedVariables file of every character and sends it to
# the bot after every logout or /reload ("Upload now" in Heatline). The bot
# posts the new finished activities. Windows PowerShell 5.1, nothing to install.
#   -Once   upload once, show the result and exit (for testing)
param([switch]$Once)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$logFile = Join-Path $here 'uploader.log'

function Write-Log($text) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $text
    if ($Once) { Write-Host $line }
    try {
        if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 512KB) { Remove-Item $logFile }
        Add-Content -Path $logFile -Value $line -Encoding UTF8
    } catch { }
}

$cfgPath = Join-Path $here 'config.json'
if (-not (Test-Path $cfgPath)) { Write-Log "config.json missing - copy config.example.json to config.json"; exit 1 }
$cfg = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$server = $cfg.server.TrimEnd('/')
$interval = 15
if ($cfg.intervalSeconds) { $interval = [int]$cfg.intervalSeconds }

# Heatline keeps its activities per character:
#   ...\WTF\Account\<ACCOUNT>\<Realm>\<Character>\SavedVariables\Heatline.lua
function Find-Files {
    if ($cfg.savedVariables) { return @($cfg.savedVariables | Where-Object { Test-Path $_ }) }
    $root = $cfg.wowFolder
    if (-not $root) { $root = 'C:\Program Files (x86)\World of Warcraft' }
    if (-not (Test-Path $root)) { return @() }
    return @(Get-ChildItem -Path $root -Filter 'Heatline.lua' -Recurse -Depth 8 -ErrorAction SilentlyContinue |
        Where-Object { $_.DirectoryName -match '\\WTF\\Account\\[^\\]+\\[^\\]+\\[^\\]+\\SavedVariables$' } |
        ForEach-Object { $_.FullName })
}

function Send-File($path) {
    $headers = @{ Authorization = "Bearer $($cfg.token)" }
    $uri = "$server/upload?file=" + [uri]::EscapeDataString($path)
    $res = Invoke-RestMethod -Uri $uri -Method Post -InFile $path -Headers $headers `
        -ContentType 'text/plain; charset=utf-8' -TimeoutSec 120
    Write-Log ("uploaded {0}: {1} activities, {2} new posted" -f $res.character, $res.activities, $res.posted)
}

$seen = @{}
$files = Find-Files
if ($files.Count -eq 0) { Write-Log "no Heatline.lua found - set wowFolder or savedVariables in config.json" }
else { Write-Log ("watching: " + ($files -join ', ')) }

while ($true) {
    foreach ($f in (Find-Files)) {
        try {
            $t = (Get-Item $f).LastWriteTimeUtc
            if ($Once -or -not $seen.ContainsKey($f) -or $seen[$f] -ne $t) {
                Start-Sleep -Seconds 2          # let WoW finish writing
                Send-File $f
                $seen[$f] = (Get-Item $f).LastWriteTimeUtc
            }
        } catch {
            Write-Log ("upload failed for {0}: {1}" -f $f, $_.Exception.Message)
            if ($Once) { exit 1 }
        }
    }
    if ($Once) { exit 0 }
    Start-Sleep -Seconds $interval
}
