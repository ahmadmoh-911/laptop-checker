# Laptop Checker - data collector (reads real values from Windows, writes data.js)
# Works on Windows PowerShell 5.1. Some disk counters need Administrator.
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$R = [ordered]@{}
$R.generated = (Get-Date).ToString('yyyy-MM-dd HH:mm')
$R.isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$R.errors = @()

function Try-Run($name, [scriptblock]$sb) {
  try { & $sb } catch { $script:R.errors += "$name : $($_.Exception.Message)"; $null }
}

# ---- System ----
$R.system = Try-Run 'system' {
  $cs = Get-CimInstance Win32_ComputerSystem
  $bios = Get-CimInstance Win32_BIOS
  $os = Get-CimInstance Win32_OperatingSystem
  $prod = Get-CimInstance Win32_ComputerSystemProduct
  [ordered]@{
    manufacturer = "$($cs.Manufacturer)".Trim()
    model = "$($cs.Model)".Trim()
    productName = "$($prod.Name)".Trim()
    serial = "$($bios.SerialNumber)".Trim()
    biosVersion = "$($bios.SMBIOSBIOSVersion)".Trim()
    biosDate = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { '' }
    os = ("$($os.Caption)" -replace '^[^A-Za-z]+','').Trim()
    osVersion = "$($os.Version)"
    osBuild = "$($os.BuildNumber)"
    installDate = if ($os.InstallDate) { $os.InstallDate.ToString('yyyy-MM-dd') } else { '' }
    lastBoot = if ($os.LastBootUpTime) { $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm') } else { '' }
  }
}

# ---- CPU ----
$R.cpu = Try-Run 'cpu' {
  $c = Get-CimInstance Win32_Processor | Select-Object -First 1
  [ordered]@{
    name = "$($c.Name)".Trim()
    cores = [int]$c.NumberOfCores
    threads = [int]$c.NumberOfLogicalProcessors
    maxMHz = [int]$c.MaxClockSpeed
    virtualization = [bool]$c.VirtualizationFirmwareEnabled
    loadPercent = [int]$c.LoadPercentage
  }
}

# ---- RAM ----
$R.ram = Try-Run 'ram' {
  $mods = @(Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
    [ordered]@{
      sizeGB = [math]::Round($_.Capacity / 1GB, 1)
      speed = [int]$_.Speed
      configuredSpeed = [int]$_.ConfiguredClockSpeed
      manufacturer = "$($_.Manufacturer)".Trim()
      part = "$($_.PartNumber)".Trim()
      slot = "$($_.DeviceLocator)".Trim()
      bank = "$($_.BankLabel)".Trim()
      formFactor = [int]$_.FormFactor
    }
  })
  $arr = Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1
  $cs = Get-CimInstance Win32_ComputerSystem
  [ordered]@{
    totalGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
    modules = $mods
    slotsReported = [int]$arr.MemoryDevices
    maxCapacityGB = if ($arr.MaxCapacityEx) { [math]::Round($arr.MaxCapacityEx / 1MB, 0) } else { 0 }
  }
}

# ---- GPU ----
$R.gpu = Try-Run 'gpu' {
  @(Get-CimInstance Win32_VideoController | ForEach-Object {
    [ordered]@{
      name = "$($_.Name)".Trim()
      driver = "$($_.DriverVersion)"
      status = "$($_.Status)"
      errorCode = [int]$_.ConfigManagerErrorCode
      resX = [int]$_.CurrentHorizontalResolution
      resY = [int]$_.CurrentVerticalResolution
      refresh = [int]$_.CurrentRefreshRate
      pnp = "$($_.PNPDeviceID)"
    }
  })
}
# NVIDIA/AMD devices even without a driver (vendor id in hardware id)
$R.gpuHardware = Try-Run 'gpuHw' {
  @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.PNPDeviceID -match '^PCI\\VEN_(10DE|1002|8086)' -and ($_.PNPClass -eq 'Display' -or $_.Name -match 'Video|Display|Graphics|NVIDIA|Radeon') } | ForEach-Object {
    [ordered]@{ name = "$($_.Name)"; vendor = if ($_.PNPDeviceID -match 'VEN_10DE') {'NVIDIA'} elseif ($_.PNPDeviceID -match 'VEN_1002') {'AMD'} else {'Intel'}; errorCode = [int]$_.ConfigManagerErrorCode }
  })
}

# ---- Display (native panel size) ----
$R.display = Try-Run 'display' {
  $p = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams | Select-Object -First 1
  $modes = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorListedSupportedSourceModes | Select-Object -First 1
  $best = $null
  if ($modes) { $best = $modes.MonitorSourceModes | Sort-Object { $_.HorizontalActivePixels * $_.VerticalActivePixels } -Descending | Select-Object -First 1 }
  $diag = 0
  if ($p -and $p.MaxHorizontalImageSize -gt 0) { $diag = [math]::Round([math]::Sqrt([math]::Pow($p.MaxHorizontalImageSize,2) + [math]::Pow($p.MaxVerticalImageSize,2)) / 2.54, 1) }
  [ordered]@{
    diagonalInch = $diag
    nativeX = if ($best) { [int]$best.HorizontalActivePixels } else { 0 }
    nativeY = if ($best) { [int]$best.VerticalActivePixels } else { 0 }
  }
}

# ---- Disks ----
$R.disks = Try-Run 'disks' {
  @(Get-PhysicalDisk | ForEach-Object {
    $rc = $null
    try { $rc = $_ | Get-StorageReliabilityCounter -ErrorAction Stop } catch {}
    [ordered]@{
      name = "$($_.FriendlyName)".Trim()
      media = "$($_.MediaType)"
      bus = "$($_.BusType)"
      sizeGB = [math]::Round($_.Size / 1GB, 0)
      health = "$($_.HealthStatus)"
      operational = "$($_.OperationalStatus -join ',')"
      wear = if ($rc -and $null -ne $rc.Wear) { [int]$rc.Wear } else { $null }
      tempC = if ($rc -and $rc.Temperature) { [int]$rc.Temperature } else { $null }
      powerOnHours = if ($rc -and $rc.PowerOnHours) { [int]$rc.PowerOnHours } else { $null }
      readErrors = if ($rc -and $null -ne $rc.ReadErrorsTotal) { [int]$rc.ReadErrorsTotal } else { $null }
      writeErrors = if ($rc -and $null -ne $rc.WriteErrorsTotal) { [int]$rc.WriteErrorsTotal } else { $null }
      reliabilityRead = [bool]$rc
    }
  })
}
$R.volumes = Try-Run 'volumes' {
  @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
    [ordered]@{ letter = $_.DeviceID; sizeGB = [math]::Round($_.Size/1GB,0); freeGB = [math]::Round($_.FreeSpace/1GB,0) }
  })
}

# ---- Battery (powercfg XML = same numbers as the battery report) ----
$R.battery = Try-Run 'battery' {
  $xmlPath = Join-Path $env:TEMP 'lc_battery.xml'
  Remove-Item $xmlPath -ErrorAction SilentlyContinue
  & powercfg /batteryreport /xml /output "$xmlPath" | Out-Null
  $out = [ordered]@{ present = $false }
  if (Test-Path $xmlPath) {
    [xml]$x = Get-Content $xmlPath -Raw
    $b = $x.BatteryReport.Batteries.Battery | Select-Object -First 1
    if ($b) {
      $out.present = $true
      $out.name = "$($b.Id)"
      $out.manufacturer = "$($b.Manufacturer)"
      $out.serial = "$($b.SerialNumber)"
      $out.chemistry = "$($b.Chemistry)"
      $out.design = [int]$b.DesignCapacity
      $out.full = [int]$b.FullChargeCapacity
      $out.cycles = [int]$b.CycleCount
    }
    $hist = @()
    foreach ($h in $x.BatteryReport.History.HistoryEntry) {
      $hist += [ordered]@{ start = "$($h.StartDate)".Substring(0,10); end = "$($h.EndDate)".Substring(0,10); full = [int]$h.FullChargeCapacity; design = [int]$h.DesignCapacity }
    }
    $out.history = $hist
    $life = $x.BatteryReport.RuntimeEstimates.FullChargeCapacity
    if ($life) { $out.estActive = "$($life.ActiveRuntime)" }
  }
  $wb = Get-CimInstance Win32_Battery | Select-Object -First 1
  if ($wb) { $out.chargePercent = [int]$wb.EstimatedChargeRemaining; $out.statusCode = [int]$wb.BatteryStatus }
  $out
}

# ---- Windows activation ----
$R.activation = Try-Run 'activation' {
  $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" | Select-Object -First 1
  $svc = Get-CimInstance SoftwareLicensingService
  $kmsHost = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SoftwareProtectionPlatform' -ErrorAction SilentlyContinue).KeyManagementServiceName
  [ordered]@{
    status = [int]$lic.LicenseStatus
    name = "$($lic.Name)"
    channel = "$($lic.Description)"
    kmsHost = "$kmsHost"
    biosKeyEdition = "$($svc.OA3xOriginalProductKeyDescription)"
    hasBiosKey = [bool]$svc.OA3xOriginalProductKey
  }
}

# ---- Devices with problems ----
$R.badDevices = Try-Run 'badDevices' {
  @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 -and $_.ConfigManagerErrorCode -ne $null } | ForEach-Object {
    [ordered]@{ name = if ($_.Name) { "$($_.Name)" } else { "$($_.PNPDeviceID)" }; code = [int]$_.ConfigManagerErrorCode; cls = "$($_.PNPClass)" }
  })
}

# ---- Peripherals ----
$R.devices = Try-Run 'devices' {
  $pnp = Get-CimInstance Win32_PnPEntity
  [ordered]@{
    cameras = @($pnp | Where-Object { $_.PNPClass -in @('Camera','Image') } | ForEach-Object { "$($_.Name)" })
    audio = @(Get-CimInstance Win32_SoundDevice | ForEach-Object { "$($_.Name)" })
    mics = @($pnp | Where-Object { $_.PNPClass -eq 'AudioEndpoint' -and $_.Name -match 'Microphone|Mic' } | ForEach-Object { "$($_.Name)" })
    speakers = @($pnp | Where-Object { $_.PNPClass -eq 'AudioEndpoint' -and $_.Name -match 'Speaker|Headphone' } | ForEach-Object { "$($_.Name)" })
    wifi = @(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -and $_.Name -match 'Wi-?Fi|Wireless|802\.11|WLAN' } | ForEach-Object { "$($_.Name)" })
    ethernet = @(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -and $_.Name -match 'Ethernet|GbE|Family Controller' -and $_.Name -notmatch 'Wi-?Fi|Wireless|Bluetooth|Virtual' } | ForEach-Object { "$($_.Name)" })
    bluetooth = @($pnp | Where-Object { $_.PNPClass -eq 'Bluetooth' -and $_.Name -match 'Adapter|Radio|Wireless|Intel|Realtek|Qualcomm|Atheros|MediaTek|Broadcom|Generic Bluetooth' -and $_.Name -notmatch 'Transport|Enumerator|Protocol|LE Generic|Service' } | ForEach-Object { "$($_.Name)" } | Select-Object -First 2)
    touchpad = @($pnp | Where-Object { $_.Name -match 'Touch ?pad|Precision Touch|Synaptics|ELAN|I2C HID Device|ThinkPad Pointing' -and $_.Name -notmatch 'event timer' } | ForEach-Object { "$($_.Name)" } | Select-Object -First 2)
    usbControllers = @(Get-CimInstance Win32_USBController | ForEach-Object { "$($_.Name)" })
  }
}

# ---- Temperature (ACPI, needs admin; may be missing on many laptops) ----
$R.thermal = Try-Run 'thermal' {
  @(Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop | ForEach-Object { [math]::Round(($_.CurrentTemperature / 10) - 273.15, 1) })
}

$json = $R | ConvertTo-Json -Depth 8
$js = "window.REPORT = " + $json + ";"
[IO.File]::WriteAllText((Join-Path $here 'data.js'), $js, (New-Object Text.UTF8Encoding($false)))
Write-Host "Done. data.js written."
