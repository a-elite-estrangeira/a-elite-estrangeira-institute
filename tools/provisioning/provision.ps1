# Deterministic Windows surface for automation.
# Idempotent: checks current state first, applies only what differs,
# logs CHANGED / OK per step. Running twice = zero changes the 2nd time.
# Reversible: every value below is a per-user registry setting or user
# environment variable; delete the value or set it back to revert.
# Installs nothing, removes nothing, touches no network, no startup
# entries, no browser profiles, no encrypted volumes.

$ErrorActionPreference = 'Continue'
$script:Changed = 0
$script:Ok = 0
$script:Failed = 0

function Set-RegValue($Path, $Name, $Value, $Type = 'DWord') {
    $current = $null
    try { $current = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name } catch {}
    $same = $false
    if ($null -ne $current) {
        if ($current -is [byte[]] -and $Value -is [byte[]]) {
            $same = (($current -join ',') -eq ($Value -join ','))
        } else { $same = ("$current" -eq "$Value") }
    }
    if ($same) {
        Write-Output "OK      $Path\$Name = $Value"
        $script:Ok++
        return
    }
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
        $verify = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name
        $verified = if ($verify -is [byte[]] -and $Value -is [byte[]]) {
            (($verify -join ',') -eq ($Value -join ','))
        } else { ("$verify" -eq "$Value") }
        if (-not $verified) { throw "read-back mismatch: $verify" }
        Write-Output "CHANGED $Path\$Name : $current -> $Value (verified)"
        $script:Changed++
    } catch {
        Write-Output "FAILED  $Path\$Name : $($_.Exception.Message)"
        $script:Failed++
    }
}

function Set-UserEnv($Name, $Value) {
    $current = [Environment]::GetEnvironmentVariable($Name, 'User')
    if ($current -eq $Value) {
        Write-Output "OK      env $Name = $Value"
        $script:Ok++
        return
    }
    [Environment]::SetEnvironmentVariable($Name, $Value, 'User')
    $verify = [Environment]::GetEnvironmentVariable($Name, 'User')
    if ($verify -eq $Value) {
        Write-Output "CHANGED env $Name : $current -> $Value (verified)"
        $script:Changed++
    } else {
        Write-Output "FAILED  env $Name : read-back $verify"
        $script:Failed++
    }
}

$advanced = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$ribbon   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Ribbon'
$desktop  = 'HKCU:\Control Panel\Desktop'
$metrics  = 'HKCU:\Control Panel\Desktop\WindowMetrics'
$push     = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications'
$quiet    = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
$assocTxt = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.txt\UserChoice'

# Explorer surface: same map every run.
Set-RegValue $advanced 'HideFileExt' 0          # extensions visible
Set-RegValue $advanced 'LaunchTo' 1             # open at This PC
Set-RegValue $advanced 'NavPaneShowAllFolders' 0
Set-RegValue $ribbon   'MinimizedStateTabletModeOff' 0  # ribbon expanded

# .txt opens in Notepad: no "Application not found" modal mid-cycle.
# UserChoice is hash-protected on modern Windows; only report, never
# force it. The ProgId fallback below covers machines without a choice.
$choice = $null
try { $choice = (Get-ItemProperty -Path $assocTxt -Name 'ProgId' -ErrorAction Stop).ProgId } catch {}
if ($choice -match 'txtfile|Notepad|notepad') {
    Write-Output "OK      .txt association = $choice"
    $script:Ok++
} elseif ($choice) {
    Write-Output "NOTE    .txt association = $choice (user choice kept, not forced)"
    $script:Ok++
} else {
    Set-RegValue 'HKCU:\Software\Classes\.txt' '(Default)' 'txtfile' 'String'
}

# Legacy environment names: copy the value to the name without the
# decorative prefix, then remove the old name. Product-identity names
# stay. Second run finds nothing to migrate.
$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
if ($envKey) {
    foreach ($legacyName in @($envKey.GetValueNames())) {
        if ($legacyName -match '^ELITE_(?!ESTRANGEIRA_)(.+)$') {
            $newName = $Matches[1]
            $value = [Environment]::GetEnvironmentVariable($legacyName, 'User')
            if ($null -ne $value -and
                -not [Environment]::GetEnvironmentVariable($newName, 'User')) {
                [Environment]::SetEnvironmentVariable($newName, $value, 'User')
            }
            [Environment]::SetEnvironmentVariable($legacyName, $null, 'User')
            Write-Output "CHANGED env $legacyName -> $newName (migrated)"
            $script:Changed++
        }
    }
    $envKey.Close()
}

# Operator environment.
Set-UserEnv 'CDP_PORT' '9222'
Set-UserEnv 'CYCLE_STATE' 'D:\A Elite Estrangeira\cycle-state.json'

# Local database born with the institute: the application starts the
# listener and instance services itself when they are stopped, so the
# machine only declares which services and client belong to it. No
# password anywhere: local external authentication only. Absent
# database = note only, nothing installed, nothing forced.
$listener = Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match 'TNSListener$' } | Select-Object -First 1
$instance = Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match 'Service[A-Z][A-Za-z0-9]*$' } |
    Select-Object -First 1
$client = Get-Command sqlplus -ErrorAction SilentlyContinue
if ($instance) {
    $sid = $instance.Name -replace '^.*Service', ''
    Set-UserEnv 'DATABASE_INSTANCE_SERVICE' $instance.Name
    if ($listener) {
        Set-UserEnv 'DATABASE_LISTENER_SERVICE' $listener.Name
    }
    if (-not [Environment]::GetEnvironmentVariable(
            'DATABASE_SERVICE', 'User')) {
        Set-UserEnv 'DATABASE_SERVICE' ($sid + 'PDB1')
    } else {
        Write-Output "OK      env DATABASE_SERVICE kept"
        $script:Ok++
    }
    if ($client) {
        Set-UserEnv 'DATABASE_CLIENT' $client.Source
    }
} else {
    Write-Output 'NOTE    local database instance service not found'
    $script:Ok++
}

# Visual effects off: UIA rectangles and screenshots settle instantly,
# no animation frames between sense and act. Reversible per value.
Set-RegValue $desktop 'UserPreferencesMask' ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) 'Binary'
Set-RegValue $metrics 'MinAnimate' '0' 'String'
Set-RegValue $advanced 'TaskbarAnimations' 0
Set-RegValue $desktop 'DragFullWindows' '0' 'String'
Set-RegValue $desktop 'MenuShowDelay' '0' 'String'

# Toasts do not steal focus mid-cycle. Reversible: delete the values.
Set-RegValue $push 'ToastEnabled' 0
Set-RegValue $quiet 'NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK' 0

Write-Output "RESULT changed=$script:Changed ok=$script:Ok failed=$script:Failed"
if ($script:Failed -gt 0) { exit 1 }
