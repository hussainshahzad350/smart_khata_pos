[CmdletBinding()]
param([Parameter(Mandatory)][string]$DeviceId)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$adbPath = Join-Path $env:LOCALAPPDATA 'Android\sdk\platform-tools\adb.exe'
$normalApk = Join-Path $projectRoot 'output\android\smart-khata-v4-debug.apk'
$testApk = Join-Path $projectRoot 'output\android\smart-khata-v4-device-test.apk'
$reportPath = Join-Path $projectRoot 'tmp\android-device-result.json'
foreach ($requiredPath in @($adbPath, $normalApk, $testApk)) {
    if (!(Test-Path -LiteralPath $requiredPath -PathType Leaf)) { throw "Missing required file: $requiredPath" }
}
$deviceDate = & $adbPath -s $DeviceId shell date -u '+%Y-%m-%dT%H:%M:%SZ'
if ($LASTEXITCODE -ne 0) { throw 'Cannot read the selected device clock.' }
$earliestStart = ([datetime]$deviceDate.Trim()).ToUniversalTime().AddSeconds(-2)
try {
    & $adbPath -s $DeviceId install -r $testApk
    if ($LASTEXITCODE -ne 0) { throw 'Standalone test APK installation failed.' }
    & $adbPath -s $DeviceId shell am force-stop com.smartkhata.smart_khata_app
    & $adbPath -s $DeviceId shell am start -n com.smartkhata.smart_khata_app/.MainActivity
    if ($LASTEXITCODE -ne 0) { throw 'Standalone test app launch failed.' }
    Write-Output 'Standalone device test launched; waiting for its local result.'
    $deadline = [DateTime]::UtcNow.AddMinutes(6)
    $freshResult = $null
    while ([DateTime]::UtcNow -lt $deadline) {
        $resultText = & $adbPath -s $DeviceId shell run-as com.smartkhata.smart_khata_app cat app_flutter/v4-device-result.json 2>$null
        if ($LASTEXITCODE -eq 0 -and $resultText) {
            try {
                $candidate = ($resultText -join [Environment]::NewLine) | ConvertFrom-Json
                if (([datetime]$candidate.startedAtUtc).ToUniversalTime() -ge $earliestStart) {
                    $freshResult = $candidate
                    break
                }
            } catch { Write-Verbose 'Report is not yet complete.' }
        }
        Start-Sleep -Seconds 2
    }
    if (!$freshResult) { throw 'Timed out waiting for a fresh device-test report.' }
    $freshResult | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath
    if ($freshResult.passed -isnot [bool] -or !$freshResult.passed) {
        Write-Output ($freshResult | ConvertTo-Json -Depth 8)
        throw "Device test failed; see $reportPath"
    }
    Write-Output 'PASS: Android v4 visual/navigation and ledger verification integration test.'
    Write-Output "Report saved to $reportPath"
} finally {
    Write-Output 'Restoring the normal preview app without clearing its data.'
    & $adbPath -s $DeviceId install -r $normalApk
    if ($LASTEXITCODE -ne 0) { throw 'Normal preview restore failed; reinstall the saved normal APK.' }
    & $adbPath -s $DeviceId shell am force-stop com.smartkhata.smart_khata_app
    & $adbPath -s $DeviceId shell am start -n com.smartkhata.smart_khata_app/.MainActivity
    $savedSettingPath = Join-Path $projectRoot 'tmp\v4-original-stayon.txt'
    if (Test-Path -LiteralPath $savedSettingPath) {
        $savedSetting = (Get-Content -LiteralPath $savedSettingPath -Raw).Trim()
        if ($savedSetting -match '^\d+$') { & $adbPath -s $DeviceId shell settings put global stay_on_while_plugged_in $savedSetting }
        Remove-Item -LiteralPath $savedSettingPath
    }
}




