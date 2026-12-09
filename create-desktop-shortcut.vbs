Option Explicit
Dim shell, fso, root, target, link, wscriptPath
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
root = fso.GetParentFolderName(WScript.ScriptFullName)
target = fso.BuildPath(root, "launch-desktop.vbs")
wscriptPath = shell.ExpandEnvironmentStrings("%SystemRoot%\System32\wscript.exe")
Set link = shell.CreateShortcut(fso.BuildPath(shell.SpecialFolders("Desktop"), "x86 Studio.lnk"))
link.TargetPath = wscriptPath
link.Arguments = Chr(34) & target & Chr(34)
link.WorkingDirectory = root
link.IconLocation = fso.BuildPath(root, "desktop\assets\icon.ico") & ",0"
link.Description = "x86 Studio 1.0.0 - local assembly development environment"
link.Save
MsgBox "x86 Studio shortcut created on your desktop.", 64, "x86 Studio"
