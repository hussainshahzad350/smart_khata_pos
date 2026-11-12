[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$SdkRoot = (Join-Path $env:LOCALAPPDATA 'Android\sdk')
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$archivePath = Join-Path $projectRoot 'tmp\android\build-tools_r36_windows.zip'
$sourcePath = Join-Path $projectRoot 'tmp\android\extracted\android-16'
$expectedHash = 'F16CCFFD34DE8790DEDE813A6C7D8E2C11A27B50'
if (!(Test-Path -LiteralPath $archivePath -PathType Leaf)) {
    throw 'The verified SDK archive is missing. See docs/ANDROID_SETUP.md.'
}
if ((Get-FileHash -LiteralPath $archivePath -Algorithm SHA1).Hash -ne $expectedHash) {
    throw 'Archive does not match the checksum published in Google Android repository2-3.xml.'
}
$propertiesPath = Join-Path $sourcePath 'source.properties'
if (!(Test-Path -LiteralPath $propertiesPath) -or
    (Get-Content -LiteralPath $propertiesPath -Raw) -notmatch '(?m)^Pkg.Revision=36\.0\.0\s*$') {
    throw 'Extracted Build-Tools 36.0.0 package is missing or invalid.'
}
$buildToolsRoot = [IO.Path]::GetFullPath((Join-Path $SdkRoot 'build-tools'))
$targetPath = [IO.Path]::GetFullPath((Join-Path $buildToolsRoot '36.0.0'))
$stagePath = [IO.Path]::GetFullPath((Join-Path $buildToolsRoot 'android-16'))
$rootPrefix = $buildToolsRoot.TrimEnd('\') + '\'
if (!$targetPath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase) -or
    !$stagePath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Resolved install paths must remain inside Android SDK build-tools.'
}
if ($PSCmdlet.ShouldProcess($targetPath, 'Install checksum-verified Google Android Build-Tools 36.0.0')) {
    New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
    Get-ChildItem -LiteralPath $sourcePath -Force |
        Copy-Item -Destination $targetPath -Recurse -Force
    foreach ($required in @('aapt2.exe', 'apksigner.bat', 'source.properties')) {
        if (!(Test-Path -LiteralPath (Join-Path $targetPath $required) -PathType Leaf)) {
            throw "SDK installation is incomplete: $required is missing."
        }
    }
    # Remove only the staging folder created during this task, after checking its version.
    if (Test-Path -LiteralPath $stagePath -PathType Container) {
        $stageProperties = Join-Path $stagePath 'source.properties'
        if (!(Test-Path -LiteralPath $stageProperties) -or
            (Get-Content -LiteralPath $stageProperties -Raw) -notmatch '(?m)^Pkg.Revision=36\.0\.0\s*$') {
            throw 'SDK installed, but staging contents are unexpected; staging was preserved.'
        }
        if ($PSCmdlet.ShouldProcess($stagePath, 'Remove task-created duplicate SDK staging folder')) {
            Remove-Item -LiteralPath $stagePath -Recurse -Force
        }
    }
    Write-Output "Installed Android Build-Tools 36.0.0 at $targetPath"
}
