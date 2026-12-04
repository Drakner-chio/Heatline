# Adds the Heatline uploader to autostart (invisible) and starts it now.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $here 'HeatlineUploader.ps1'
if (-not (Test-Path (Join-Path $here 'config.json'))) {
    Write-Host 'Please copy config.example.json to config.json and fill in server and token first.'
    exit 1
}
$psArgs = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $script + '"'
$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Heatline Uploader.lnk'
$shell = New-Object -ComObject WScript.Shell
$s = $shell.CreateShortcut($lnk)
$s.TargetPath = 'powershell.exe'
$s.Arguments = $psArgs
$s.WorkingDirectory = $here
$s.WindowStyle = 7
$s.Save()
Start-Process powershell.exe -ArgumentList $psArgs -WindowStyle Hidden
Write-Host "Heatline uploader installed and started. Log: $(Join-Path $here 'uploader.log')"
