Option Explicit
Dim shell, fso, root, desktop, exe, cmd
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
root = fso.GetParentFolderName(WScript.ScriptFullName)
desktop = fso.BuildPath(root, "desktop")
exe = fso.BuildPath(desktop, "node_modules\electron\dist\electron.exe")
If Not fso.FileExists(exe) Then
    MsgBox "First run: double-click launch-desktop.cmd to install Electron.", 48, "x86 Studio"
    WScript.Quit 1
End If
shell.CurrentDirectory = desktop
cmd = Chr(34) & exe & Chr(34) & " " & Chr(34) & desktop & Chr(34)
shell.Run cmd, 1, False
