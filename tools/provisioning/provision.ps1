$ErrorActionPreference = 'Continue'
$script:Changed = 0
$script:Ok = 0
$script:Failed = 0

function Test-SameValue($Current, $Value) {
    if ($null -eq $Current) { return $false }
    if ($Current -is [byte[]] -and $Value -is [byte[]]) {
        return (($Current -join ',') -eq ($Value -join ','))
    }
    return ("$Current" -eq "$Value")
}

function Set-RegistryValue($Path, $Name, $Value, $Type = 'DWord') {
    $current = $null
    try { $current = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name } catch {}
    if (Test-SameValue $current $Value) {
        Write-Output "OK      $Path\$Name = $Value"
        $script:Ok++
        return
    }
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
        $verify = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name
        if (-not (Test-SameValue $verify $Value)) { throw "read-back mismatch: $verify" }
        Write-Output "CHANGED $Path\$Name : $current -> $Value (verified)"
        $script:Changed++
    } catch {
        Write-Output "FAILED  $Path\$Name : $($_.Exception.Message)"
        $script:Failed++
    }
}

function Set-UserEnvironmentVariable($Name, $Value) {
    $current = [Environment]::GetEnvironmentVariable($Name, 'User')
    if ($current -eq $Value) {
        Write-Output "OK      env $Name = $Value"
        $script:Ok++
        return
    }
    try {
        [Environment]::SetEnvironmentVariable($Name, $Value, 'User')
        $verify = [Environment]::GetEnvironmentVariable($Name, 'User')
        if ($verify -ne $Value) { throw "read-back mismatch: $verify" }
        Write-Output "CHANGED env $Name : $current -> $Value (verified)"
        $script:Changed++
    } catch {
        Write-Output "FAILED  env $Name : $($_.Exception.Message)"
        $script:Failed++
    }
}

$explorerAdvancedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$explorerRibbonPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Ribbon'
$desktopPath = 'HKCU:\Control Panel\Desktop'
$windowMetricsPath = 'HKCU:\Control Panel\Desktop\WindowMetrics'
$pushNotificationsPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications'
$notificationSettingsPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
$textFileChoicePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.txt\UserChoice'

Set-RegistryValue $explorerAdvancedPath 'HideFileExt' 0
Set-RegistryValue $explorerAdvancedPath 'LaunchTo' 1
Set-RegistryValue $explorerAdvancedPath 'NavPaneShowAllFolders' 0
Set-RegistryValue $explorerRibbonPath 'MinimizedStateTabletModeOff' 0

$textFileChoice = $null
try { $textFileChoice = (Get-ItemProperty -Path $textFileChoicePath -Name 'ProgId' -ErrorAction Stop).ProgId } catch {}
if ($textFileChoice -match 'txtfile|Notepad|notepad') {
    Write-Output "OK      .txt association = $textFileChoice"
    $script:Ok++
} elseif ($textFileChoice) {
    Write-Output "NOTE    .txt association = $textFileChoice (user choice kept, not forced)"
    $script:Ok++
} else {
    Set-RegistryValue 'HKCU:\Software\Classes\.txt' '(Default)' 'txtfile' 'String'
}

$environmentKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
if ($environmentKey) {
    foreach ($legacyName in @($environmentKey.GetValueNames() | Sort-Object)) {
        if ($legacyName -match '^ELITE_(?!ESTRANGEIRA_)(.+)$') {
            $newName = $Matches[1]
            $legacyValue = [Environment]::GetEnvironmentVariable($legacyName, 'User')
            $currentValue = [Environment]::GetEnvironmentVariable($newName, 'User')
            if ($null -ne $currentValue -and $currentValue -ne $legacyValue) {
                Write-Output "NOTE    env $legacyName kept: $newName already holds a different value"
                $script:Ok++
                continue
            }
            try {
                if ($null -eq $currentValue) {
                    [Environment]::SetEnvironmentVariable($newName, $legacyValue, 'User')
                }
                if ([Environment]::GetEnvironmentVariable($newName, 'User') -ne $legacyValue) {
                    throw "read-back mismatch for $newName"
                }
                [Environment]::SetEnvironmentVariable($legacyName, $null, 'User')
                if ($null -ne [Environment]::GetEnvironmentVariable($legacyName, 'User')) {
                    throw "legacy name $legacyName was not removed"
                }
                Write-Output "CHANGED env $legacyName -> $newName (migrated)"
                $script:Changed++
            } catch {
                Write-Output "FAILED  env $legacyName -> $newName : $($_.Exception.Message)"
                $script:Failed++
            }
        }
    }
    $environmentKey.Close()
}

Set-UserEnvironmentVariable 'CDP_PORT' '9222'
Set-UserEnvironmentVariable 'CYCLE_STATE' 'D:\A Elite Estrangeira\cycle-state.json'

$services = @(Get-Service -ErrorAction SilentlyContinue | Sort-Object Name)
$listenerService = $services | Where-Object { $_.Name -match 'TNSListener$' } | Select-Object -First 1
$instanceService = $services | Where-Object { $_.Name -match 'Service[A-Z][A-Za-z0-9]*$' } | Select-Object -First 1
$databaseClient = Get-Command sqlplus -ErrorAction SilentlyContinue
if ($instanceService) {
    $instanceId = $instanceService.Name -replace '^.*Service', ''
    Set-UserEnvironmentVariable 'DATABASE_INSTANCE_SERVICE' $instanceService.Name
    if ($listenerService) {
        Set-UserEnvironmentVariable 'DATABASE_LISTENER_SERVICE' $listenerService.Name
    }
    if (-not [Environment]::GetEnvironmentVariable('DATABASE_SERVICE', 'User')) {
        Set-UserEnvironmentVariable 'DATABASE_SERVICE' ($instanceId + 'PDB1')
    } else {
        Write-Output "OK      env DATABASE_SERVICE kept"
        $script:Ok++
    }
    if ($databaseClient) {
        Set-UserEnvironmentVariable 'DATABASE_CLIENT' $databaseClient.Source
    }
} else {
    Write-Output 'NOTE    local database instance service not found'
    $script:Ok++
}

Set-RegistryValue $desktopPath 'UserPreferencesMask' ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) 'Binary'
Set-RegistryValue $windowMetricsPath 'MinAnimate' '0' 'String'
Set-RegistryValue $explorerAdvancedPath 'TaskbarAnimations' 0
Set-RegistryValue $desktopPath 'DragFullWindows' '0' 'String'
Set-RegistryValue $desktopPath 'MenuShowDelay' '0' 'String'

Set-RegistryValue $pushNotificationsPath 'ToastEnabled' 0
Set-RegistryValue $notificationSettingsPath 'NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK' 0

Write-Output "RESULT changed=$script:Changed ok=$script:Ok failed=$script:Failed"
if ($script:Failed -gt 0) { exit 1 }
