Option Explicit
Dim fso, scriptDir, ps1Path, sh, cmd, rc
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
ps1Path = fso.BuildPath(scriptDir, "clevo_mode4.ps1")

Set sh = CreateObject("WScript.Shell")
cmd = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & ps1Path & """ -SilentAuto"
rc = sh.Run(cmd, 0, True)
WScript.Quit rc
