$ErrorActionPreference = 'Continue'
$iso = (Get-Volume | Where-Object { $_.FileSystem -eq 'CDFS' } | Select-Object -First 1).DriveLetter
Write-Host "ISO drive = $iso"
$base = "$iso`:\"
$infs = @(
  'viostor\w11\amd64\viostor.inf',
  'NetKVM\w11\amd64\netkvm.inf',
  'Balloon\w11\amd64\balloon.inf',
  'vioserial\w11\amd64\vioser.inf'
)
foreach ($i in $infs) {
  $p = $base + $i
  if (Test-Path $p) {
    Write-Host "installing $i"
    pnputil /add-driver $p /install
  } else { Write-Host "missing $p" }
}
Write-Host "---- problem devices ----"
pnputil /enum-devices /problem
"VIRTIO-OK" | Out-File c:\virtio.txt -Encoding ascii
Invoke-WebRequest -Uri "http://10.0.2.2/done-virtio" -UseBasicParsing -TimeoutSec 10 | Out-Null
