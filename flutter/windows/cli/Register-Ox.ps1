#requires -Version 7.0
param([switch]$Unregister)

$ErrorActionPreference = 'Stop'
$bundle = [IO.Path]::GetFullPath($PSScriptRoot)
if (!$Unregister -and !(Test-Path -LiteralPath (Join-Path $bundle 'ox.exe') -PathType Leaf)) {
    throw '请解压完整的 OrionekoX 桌面包后再注册命令。'
}
if ($bundle.Contains(';')) {
    throw '请将桌面包解压到目录名不含分号的位置。'
}

$root = [Microsoft.Win32.Registry]::CurrentUser
$environment = $root.CreateSubKey('Environment')
$settings = $root.CreateSubKey('Software\OrionekoX\Desktop')
$marker = 'RegisteredCommandDirectory'
try {
    $old = $environment.GetValue('Path', $null, 'DoNotExpandEnvironmentNames')
    $kind = if ($null -eq $old) { 'ExpandString' } else { $environment.GetValueKind('Path') }
    $previous = $settings.GetValue($marker, '')
    $parts = [Collections.Generic.List[string]]::new()
    if (![string]::IsNullOrEmpty($old)) { $parts.AddRange([string[]]($old -split ';')) }
    if ($previous) {
        for ($index = $parts.Count - 1; $index -ge 0; $index--) {
            if ($parts[$index] -ieq $previous) {
                $parts.RemoveAt($index)
                break
            }
        }
    }
    $owned = ''
    if (!$Unregister -and $parts -inotcontains $bundle) {
        $parts.Add($bundle)
        $owned = $bundle
    }
    $next = $parts -join ';'
    if ($next -cne $old -and ($next -or $null -ne $old)) {
        $environment.SetValue('Path', $next, $kind)
    }
    if ($owned) { $settings.SetValue($marker, $owned, 'String') }
    else { $settings.DeleteValue($marker, $false) }
}
finally {
    $settings.Dispose()
    $environment.Dispose()
}

if (!('OxCommandEnvironment' -as [type])) {
    Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class OxCommandEnvironment {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeout(IntPtr window, uint message,
        UIntPtr wParam, string setting, uint flags, uint timeout, out UIntPtr result);
}
'@
}
$result = [UIntPtr]::Zero
[void][OxCommandEnvironment]::SendMessageTimeout(
    [IntPtr]0xffff, 0x001a, [UIntPtr]::Zero, 'Environment', 2, 250, [ref]$result)
if ($Unregister) { Write-Output '已移除 OrionekoX 的用户级命令入口。' }
else { Write-Output '已注册 ox。重新打开终端后运行 ox doctor。' }
