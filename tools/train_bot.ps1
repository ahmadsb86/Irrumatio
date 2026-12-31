# Trains the bot through a night: starts bot.train again if it stops before it is done.
# Safe to run again after the power went out, it goes on from the last save.
# -More: further options for bot.train, such as "--begin runs/bot/night1/final.pt".
param([Parameter(Mandatory)][string]$Run, [double]$Hours = 8, [string]$More = "")

$ErrorActionPreference = "Continue"
Set-Location (Split-Path $PSScriptRoot)
$folder = "runs\bot\$Run"
New-Item -ItemType Directory -Force $folder | Out-Null
for ($try = 1; $try -le 40; $try++) {
	if (Test-Path "$folder\final.pt") { "done"; exit 0 }
	"start $try at $(Get-Date -Format s)" | Out-File "$folder\starts.txt" -Append -Encoding utf8
	cmd /c "python -u -m bot.train --run $Run --hours $Hours $More >> $folder\out.txt 2>&1"
	Start-Sleep 20
}
"gave up after 40 starts"
exit 1
