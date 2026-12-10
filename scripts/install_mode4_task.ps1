param(
    [switch]$Uninstall,
    [string]$TaskName = "Clevo_AutoMode4"
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$vbsPath = Join-Path $scriptDir "run_mode4_silent.vbs"
if (-not $Uninstall -and -not (Test-Path $vbsPath)) {
    throw "Missing launcher: $vbsPath"
}

$svc = New-Object -ComObject "Schedule.Service"
$svc.Connect()
$root = $svc.GetFolder("\")

if ($Uninstall) {
    try {
        $root.DeleteTask($TaskName, 0)
        Write-Host "Removed scheduled task: \$TaskName"
    } catch {
        Write-Host "Task \$TaskName not found or already removed."
    }
    exit 0
}

$userId = "{0}\{1}" -f $env:USERDOMAIN, $env:USERNAME

function Register-Mode4Task([bool]$IncludeWakeTrigger) {
    $td = $svc.NewTask(0)
    $td.RegistrationInfo.Description = "Silently switch Clevo V25xRNx EC to Mode 4 (0x19000042) after logon/resume to bypass 180W _Q6C GPU throttle."
    $td.RegistrationInfo.Author = $userId

    # Principal: current user, interactive logon, standard privilege (no UAC needed)
    $td.Principal.UserId = $userId
    $td.Principal.LogonType = 3   # TASK_LOGON_INTERACTIVE_TOKEN
    $td.Principal.RunLevel = 0    # TASK_RUNLEVEL_LUA

    # Settings
    $td.Settings.Enabled = $true
    $td.Settings.AllowDemandStart = $true
    $td.Settings.StartWhenAvailable = $true
    $td.Settings.DisallowStartIfOnBatteries = $false
    $td.Settings.StopIfGoingOnBatteries = $false
    $td.Settings.ExecutionTimeLimit = "PT5M"
    $td.Settings.MultipleInstances = 3  # TASK_INSTANCES_STOP_EXISTING
    $td.Settings.Hidden = $false

    # Trigger 1: At logon of current user, delayed 15s (let CCDCHUService init first)
    $tLogon = $td.Triggers.Create(9)    # TASK_TRIGGER_LOGON
    $tLogon.UserId = $userId
    $tLogon.Delay = "PT15S"
    $tLogon.Enabled = $true

    if ($IncludeWakeTrigger) {
        # Trigger 2: Resume from sleep (Power-Troubleshooter Event ID 1), delayed 10s
        $tWake = $td.Triggers.Create(0) # TASK_TRIGGER_EVENT
        $tWake.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"
        $tWake.Delay = "PT10S"
        $tWake.Enabled = $true
    }

    # Action: wscript.exe (zero console flash)
    $act = $td.Actions.Create(0)        # TASK_ACTION_EXEC
    $act.Path = "$env:SystemRoot\System32\wscript.exe"
    $act.Arguments = "//B //NoLogo `"$vbsPath`""
    $act.WorkingDirectory = $scriptDir

    # TASK_CREATE_OR_UPDATE = 6
    $null = $root.RegisterTaskDefinition($TaskName, $td, 6, $userId, $null, 3, $null)
}

try {
    Register-Mode4Task -IncludeWakeTrigger $true
    Write-Host "Registered scheduled task '\$TaskName' for $userId (Triggers: AtLogOn +15s, SleepResume +10s)."
} catch {
    Write-Warning ("Full trigger registration failed ({0}); retrying with AtLogOn trigger only..." -f $_.Exception.Message)
    Register-Mode4Task -IncludeWakeTrigger $false
    Write-Host "Registered scheduled task '\$TaskName' for $userId (Trigger: AtLogOn +15s)."
}

$task = $root.GetTask($TaskName)
Write-Host ("Task State={0}, Enabled={1}" -f $task.State, $task.Enabled)
Write-Host ("Action Path: {0}" -f $vbsPath)
