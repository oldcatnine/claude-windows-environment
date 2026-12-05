[CmdletBinding()]
param(
    [ValidateSet('Apply', 'Restore', 'Status')]
    [string] $Action = 'Status',
    [switch] $SystemWide,
    [switch] $Json,
    [string] $OwnerSid
)

$ErrorActionPreference = 'Stop'
$stateFolder = Join-Path $env:LOCALAPPDATA 'CleanIPEnvironmentSwitch'
$snapshotPath = Join-Path $stateFolder 'original.json'
$regionKey = 'Control Panel\International'
$timeZoneTool = Join-Path $env:SystemRoot 'System32\tzutil.exe'
$targetTimeZone = 'Pacific Standard Time'
$targetCulture = 'en-US'
$targetDns = @('1.1.1.1', '1.0.0.1')

function Get-PhysicalDns {
    foreach ($adapter in (Get-NetAdapter -Physical | Where-Object Status -in @('Up', 'Disconnected'))) {
        $interfacePath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($adapter.InterfaceGuid)"
        $current = Get-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4
        if (!$current) { continue }
        $manual = (Get-ItemProperty -LiteralPath $interfacePath).NameServer
        [pscustomobject]@{
            Name = $adapter.Name
            Guid = [string] $adapter.InterfaceGuid
            Static = @($manual -split '[,;\s]+' | Where-Object { $_ })
            Effective = @($current.ServerAddresses | Where-Object { $_ })
        }
    }
}

function Set-PhysicalDns($Adapter, [string[]] $Servers) {
    $match = Get-NetAdapter -Physical | Where-Object { [string] $_.InterfaceGuid -eq $Adapter.Guid }
    if (!$match) { throw "Cannot find the saved network adapter '$($Adapter.Name)'." }
    $interface = Get-DnsClientServerAddress -InterfaceIndex $match.ifIndex -AddressFamily IPv4
    if ($Servers.Count) {
        $interface | Set-DnsClientServerAddress -ServerAddresses $Servers
    } else {
        $interface | Set-DnsClientServerAddress -ResetServerAddresses
    }
}

function Get-CloudflareDoh {
    Get-DnsClientDohServerAddress |
        Where-Object ServerAddress -in $targetDns |
        Select-Object ServerAddress, DohTemplate, AllowFallbackToUdp, AutoUpgrade
}

function Set-MachineLanguage([string] $Language) {
    if ($Language -eq 'zh-Hans-CN') { $Language = 'zh-CN' }
    Set-SystemPreferredUILanguage -Language $Language | Out-Null
}

function Set-UserDisplayLanguage([string] $Language) {
    if ($Language) { Set-WinUILanguageOverride -Language $Language }
    else { Set-WinUILanguageOverride }
}

function Assert-WindowsDns($Original, [switch] $Applying) {
    $updated = @(Get-PhysicalDns)
    foreach ($adapter in $Original.WindowsDns) {
        $new = $updated | Where-Object Guid -eq $adapter.Guid
        $expected = if ($Applying) { $targetDns } else { $adapter.Static }
        if (!$new -or ($new.Static -join ',') -ne ($expected -join ',')) {
            throw "Windows DNS verification failed for '$($adapter.Name)'."
        }
    }
}

function Restore-MachineSettings($Original) {
    $errors = @()
    foreach ($adapter in $Original.WindowsDns) {
        try { Set-PhysicalDns $adapter @($adapter.Static) }
        catch { $errors += $_.Exception.Message }
    }
    foreach ($server in $Original.WindowsDoh) {
        try {
            Set-DnsClientDohServerAddress -ServerAddress $server.ServerAddress -DohTemplate $server.DohTemplate `
                -AllowFallbackToUdp ([bool] $server.AllowFallbackToUdp) -AutoUpgrade ([bool] $server.AutoUpgrade)
        } catch { $errors += $_.Exception.Message }
    }
    try {
        if ((Get-SystemPreferredUILanguage).ToString() -ne $Original.MachineLanguage) {
            Set-MachineLanguage $Original.MachineLanguage
        }
    } catch { $errors += $_.Exception.Message }
    try { Set-UserDisplayLanguage $Original.UserDisplayLanguage }
    catch { $errors += $_.Exception.Message }
    if ($errors.Count) { throw ($errors -join [Environment]::NewLine) }
    Assert-WindowsDns $Original
    $restoredDoh = @(Get-CloudflareDoh | Sort-Object ServerAddress) | ConvertTo-Json -Compress
    $originalDoh = @($Original.WindowsDoh | Sort-Object ServerAddress) | ConvertTo-Json -Compress
    if ($restoredDoh -cne $originalDoh -or
        (Get-SystemPreferredUILanguage).ToString() -ne $Original.MachineLanguage -or
        [string] (Get-WinUILanguageOverride).Name -ne [string] $Original.UserDisplayLanguage) {
        throw 'Windows language or encrypted DNS did not match the recovery snapshot.'
    }
}
function Get-RegionValues {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($regionKey)
    if ($null -eq $key) { return }
    try {
        foreach ($name in $key.GetValueNames()) {
            [pscustomobject]@{
                Name = $name
                Value = $key.GetValue($name, $null, 'DoNotExpandEnvironmentNames')
                Kind = $key.GetValueKind($name).ToString()
            }
        }
    } finally { $key.Dispose() }
}

function Restore-Region($Original) {
    if ((Get-CurrentState).Culture -ne $Original.Culture) { Set-Culture -CultureInfo $Original.Culture }
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($regionKey, $true)
    try {
        foreach ($item in $Original.RegionValues) {
            $value = switch ($item.Kind) {
                'Binary' { [byte[]] $item.Value }
                'MultiString' { [string[]] $item.Value }
                default { $item.Value }
            }
            if ($item.Kind -eq 'Binary') { $value = [byte[]] $value }
            if ($item.Kind -eq 'MultiString') { $value = [string[]] $value }
            $key.SetValue($item.Name, $value, [Microsoft.Win32.RegistryValueKind] $item.Kind)
        }
        $keep = @($Original.RegionValues | ForEach-Object Name)
        foreach ($name in $key.GetValueNames()) {
            if ($name -notin $keep) { $key.DeleteValue($name, $false) }
        }
    } finally { $key.Dispose() }
}

function Get-CurrentState {
    $zone = & $timeZoneTool /g
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read the Windows time zone.' }
    $region = @(Get-RegionValues)
    [pscustomobject]@{
        TimeZone = $zone.Trim()
        Culture = ($region | Where-Object Name -eq 'LocaleName').Value
        RegionValues = $region
        RecoverySaved = Test-Path -LiteralPath $snapshotPath
        MachineLanguage = (Get-SystemPreferredUILanguage).ToString()
        UserDisplayLanguage = (Get-WinUILanguageOverride).Name
        WindowsDns = @(Get-PhysicalDns)
        WindowsDoh = @(Get-CloudflareDoh)
    }
}

function Set-LocalZone([string] $Zone) {
    & $timeZoneTool /s $Zone
    if ($LASTEXITCODE -ne 0) { throw "Cannot set the Windows time zone to $Zone." }
}

function Restore-Settings($Original) {
    $errors = @()
    if ($Original.IncludesMachineSettings) {
        try { Restore-MachineSettings $Original }
        catch { $errors += $_.Exception.Message }
    }
    try { Restore-Region $Original }
    catch { $errors += $_.Exception.Message }
    try { Set-LocalZone $Original.TimeZone }
    catch { $errors += $_.Exception.Message }
    if ($errors.Count) { throw ($errors -join [Environment]::NewLine) }
    $restored = Get-CurrentState
    $before = $Original.RegionValues | Sort-Object Name | ConvertTo-Json -Depth 8 -Compress
    $after = $restored.RegionValues | Sort-Object Name | ConvertTo-Json -Depth 8 -Compress
    if ($restored.TimeZone -ne $Original.TimeZone -or $before -cne $after) {
        throw 'Restore verification did not match the saved settings. The recovery file is retained.'
    }
}

$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ($OwnerSid -and $sid -ne $OwnerSid) { throw 'Run the switch as an administrator using the same Windows account.' }
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
$admin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$requiresAdmin = $Action -eq 'Apply' -and $SystemWide
if ($Action -eq 'Restore' -and (Test-Path -LiteralPath $snapshotPath)) {
    $saved = Get-Content -Raw -Encoding UTF8 -LiteralPath $snapshotPath | ConvertFrom-Json
    $requiresAdmin = [bool] $saved.IncludesMachineSettings
}
if ($requiresAdmin -and !$admin) {
    $winps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = "-NoProfile -ExecutionPolicy RemoteSigned -File `"$PSCommandPath`" -Action $Action -OwnerSid $sid"
    if ($SystemWide) { $arguments += ' -SystemWide' }
    $elevated = Start-Process -FilePath $winps -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    if ($elevated.ExitCode -ne 0) { throw "The administrator process returned exit code $($elevated.ExitCode)." }
    return
}

$lock = New-Object Threading.Mutex($false, "Local\CleanIPEnvironmentSwitch-$sid")
$hasLock = $false
try {
    try { $hasLock = $lock.WaitOne(5000) }
    catch [Threading.AbandonedMutexException] { $hasLock = $true }
    if (!$hasLock) { throw 'Another environment switch is running.' }

    $current = Get-CurrentState
    if ($Action -eq 'Status') {
        if ($Json) {
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            $current | Select-Object -ExcludeProperty RegionValues -Property * | ConvertTo-Json -Depth 6 -Compress
        } else { $current }
        return
    }
    if ($Action -eq 'Restore') {
        if (!$current.RecoverySaved) { return $current }
        $original = Get-Content -Raw -Encoding UTF8 -LiteralPath $snapshotPath | ConvertFrom-Json
        Restore-Settings $original
        Remove-Item -LiteralPath $snapshotPath
        return Get-CurrentState
    }

    $original = if ($current.RecoverySaved) {
        Get-Content -Raw -Encoding UTF8 -LiteralPath $snapshotPath | ConvertFrom-Json
    } else { $current }
    if ($SystemWide -and !$original.IncludesMachineSettings) {
        if (!(Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MUI\UILanguages\en-US')) {
            throw 'The English (United States) Windows display language pack must be installed.'
        }
        if (!$current.WindowsDns.Count -or $current.WindowsDoh.Count -ne $targetDns.Count) {
            throw 'Could not capture physical adapter DNS and the Cloudflare DoH settings.'
        }
        foreach ($property in 'MachineLanguage', 'UserDisplayLanguage', 'WindowsDns', 'WindowsDoh') {
            $original | Add-Member -NotePropertyName $property -NotePropertyValue $current.$property -Force
        }
        $original | Add-Member -NotePropertyName IncludesMachineSettings -NotePropertyValue $true -Force
        $updateSnapshot = $true
    }
    if (!$current.RecoverySaved -or $updateSnapshot) {
        [IO.Directory]::CreateDirectory($stateFolder) | Out-Null
        $pending = Join-Path $stateFolder 'original.pending'
        $original | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $pending -Encoding UTF8
        Move-Item -LiteralPath $pending -Destination $snapshotPath -Force
    }
    try {
        Set-LocalZone $targetTimeZone
        Set-Culture -CultureInfo $targetCulture
        if ($SystemWide) {
            Set-MachineLanguage $targetCulture
            Set-UserDisplayLanguage $targetCulture
            foreach ($server in $current.WindowsDoh) {
                Set-DnsClientDohServerAddress -ServerAddress $server.ServerAddress -DohTemplate $server.DohTemplate `
                    -AllowFallbackToUdp $true -AutoUpgrade $true
            }
            foreach ($adapter in $original.WindowsDns) { Set-PhysicalDns $adapter $targetDns }
            Assert-WindowsDns $original -Applying
            if ((Get-SystemPreferredUILanguage).ToString() -ne $targetCulture -or
                (Get-WinUILanguageOverride).Name -ne $targetCulture -or
                @(Get-CloudflareDoh | Where-Object AutoUpgrade).Count -ne $targetDns.Count) {
                throw 'Global language or encrypted DNS verification failed.'
            }
        }
        Get-CurrentState
    } catch {
        $failure = $_
        try {
            $original = Get-Content -Raw -Encoding UTF8 -LiteralPath $snapshotPath | ConvertFrom-Json
            Restore-Settings $original
            Remove-Item -LiteralPath $snapshotPath
        } catch {
            throw "Apply failed: $($failure.Exception.Message). Restore needs another attempt: $($_.Exception.Message)"
        }
        throw $failure
    }
} finally {
    if ($hasLock) { $lock.ReleaseMutex() }
    $lock.Dispose()
}
