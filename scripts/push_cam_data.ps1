# Polls arlo-cam-api (GET only — gentle polling keeps near-empty Ultras charging, per home-dashboard CLAUDE.md)
# and pushes cams.json to GitHub so the Pages dashboard stays fresh. Runs every 10 min via Task Scheduler.
$ErrorActionPreference = "Stop"

$Cams = @(
  @{ id = "back_porch_left";  name = "Back Porch Left";  serial = "A454297RD0A30" },
  @{ id = "back_porch_right"; name = "Back Porch Right"; serial = "A4542976D1127" },
  @{ id = "little_garage";    name = "Little Garage";    serial = "A815287HD022D" },   # FB1001B Pro 3, local via arlo-cam-api
  @{ id = "big_garage";       name = "Big Garage";       serial = "A815277SD0862" }    # FB1001, local via arlo-cam-api
)
$Hosts = @("http://100.119.124.66:5000", "http://192.168.50.245:5000")  # tailscale arlo-base, then LAN brick

function Get-CameraStatus($serial) {
  foreach ($h in $Hosts) {
    try {
      return Invoke-RestMethod -Uri "$h/device/$serial" -TimeoutSec 8 | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    } catch { continue }
  }
  return $null
}

$cameras = @()
foreach ($c in $Cams) {
  $s = Get-CameraStatus $c.serial
  if ($null -eq $s) { exit 1 }   # both hosts down: leave file alone so the page shows data age
  $cameras += [ordered]@{
    id              = $c.id
    name            = $c.name
    serial          = $c.serial
    battery_percent = [int]($s.BatPercent ?? -1)
    critical        = [bool]($s.CriticalBatStatus ?? 0)
    battery_voltage = [double]($s.Bat1Volt ?? 0)
    charging_state  = [string]($s.ChargingState ?? "Unknown")
    charger_tech    = [string]($s.ChargerTech ?? "")
    temperature_c   = $s.Temperature
    signal          = $s.SignalStrengthIndicator
    offline_secs    = [int]($s.CameraOffline ?? 0)
    online_secs     = [int]($s.CameraOnline ?? 0)
  }
}

$payload = [ordered]@{
  updated  = [datetime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ss") + "Z"
  source   = "arlo-cam-api on brick"
  cameras  = $cameras
}
$json = ($payload | ConvertTo-Json -Depth 6)

# Push via GitHub contents API (keeps repo history small, no local clone needed)
$repo = "RumblinTum/camera-dashboard"
$existing = gh api "repos/$repo/contents/cams.json" --jq .sha 2>$null
$body = @{ message = "data: $($payload.updated)"; content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)) }
if ($existing) { $body["sha"] = $existing }

$jsonBodyFile = Join-Path $env:TEMP "cams_body.json"
$body | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 $jsonBodyFile
gh api "repos/$repo/contents/cams.json" --method PUT --input $jsonBodyFile --jq .content.sha | Out-Null
Remove-Item $jsonBodyFile

Write-Output "pushed $($payload.updated) ($($cameras.Count) cameras)"