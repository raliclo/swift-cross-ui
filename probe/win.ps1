$ErrorActionPreference = 'Continue'
"version: $([Environment]::OSVersion.VersionString); $((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').ProductName)"
whoami; "elevated: $(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))"
Get-AppxPackage -AllUsers *People* | Select-Object Name, Version
Get-AppxPackage -AllUsers *Outlook* | Select-Object Name, Version
Add-Type -AssemblyName System.Runtime.WindowsRuntime, System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
[ComImport, Guid("3E68D4BD-7135-4D10-8018-9FB6D9F33FA1"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IInitializeWithWindow { void Initialize(IntPtr hwnd); }
public static class Interop {
  public static string Init(object o, IntPtr h) { try { ((IInitializeWithWindow)o).Initialize(h); return "IInitializeWithWindow: ok"; } catch (Exception e) { return "IInitializeWithWindow: " + e.GetType().Name + " " + e.Message; } }
}
'@
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, $type, $seconds = 15) {
    $task = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
    $end = (Get-Date).AddSeconds($seconds)
    while (-not $task.IsCompleted -and (Get-Date) -lt $end) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
    if (-not $task.IsCompleted) { return "still running after $seconds s" }
    if ($task.IsFaulted) { return "FAULT 0x{0:x8} {1}" -f $task.Exception.InnerException.HResult, $task.Exception.InnerException.Message }
    "result: $($task.Result)"; $task.Result
}
function Shot($n) { $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); $i.Save("C:\probe\$n.png") }
New-Item -ItemType Directory -Force C:\probe | Out-Null
$form = New-Object Windows.Forms.Form; $form.Text = 'probe'; $form.Width = 800; $form.Height = 600; $form.Show(); $form.Activate()
[Windows.ApplicationModel.Contacts.ContactPicker, Windows.ApplicationModel.Contacts, ContentType = WindowsRuntime] | Out-Null
[Windows.ApplicationModel.Contacts.ContactManager, Windows.ApplicationModel.Contacts, ContentType = WindowsRuntime] | Out-Null
"== IsSupportedAsync"; try { Await ([Windows.ApplicationModel.Contacts.ContactPicker]::IsSupportedAsync()) ([bool]) } catch { "threw $_" }
"== PickContactsAsync"
$picker = New-Object Windows.ApplicationModel.Contacts.ContactPicker
[Interop]::Init($picker, $form.Handle)
try { $op = $picker.PickContactsAsync(); Start-Sleep 1; Shot contactpicker; Await $op ([System.Collections.Generic.IList[Windows.ApplicationModel.Contacts.Contact]]) } catch { "threw 0x{0:x8} {1}" -f $_.Exception.InnerException.HResult, $_ }
Shot contactpicker-after
"== PickContactAsync"
try { $op = $picker.PickContactAsync(); Await $op ([Windows.ApplicationModel.Contacts.Contact]) } catch { "threw 0x{0:x8} {1}" -f $_.Exception.InnerException.HResult, $_ }
"== RequestStoreAsync(AllContactsReadOnly)"
try { $op = [Windows.ApplicationModel.Contacts.ContactManager]::RequestStoreAsync([Windows.ApplicationModel.Contacts.ContactStoreAccessType]::AllContactsReadOnly); Await $op ([Windows.ApplicationModel.Contacts.ContactStore]) } catch { "threw 0x{0:x8} {1}" -f $_.Exception.InnerException.HResult, $_ }
"== RequestStoreAsync(AppContactsReadWrite)"
try { $op = [Windows.ApplicationModel.Contacts.ContactManager]::RequestStoreAsync([Windows.ApplicationModel.Contacts.ContactStoreAccessType]::AppContactsReadWrite); Await $op ([Windows.ApplicationModel.Contacts.ContactStore]) } catch { "threw 0x{0:x8} {1}" -f $_.Exception.InnerException.HResult, $_ }
"== contract providers"
Get-ChildItem 'HKLM:\SOFTWARE\Classes\Extensions\ContractId' -ErrorAction SilentlyContinue | Where-Object Name -match 'ontact' | ForEach-Object { $_.Name; Get-ChildItem "$($_.PSPath)\PackageId" -ErrorAction SilentlyContinue | ForEach-Object Name }
Get-ChildItem 'HKCU:\SOFTWARE\Classes\Extensions\ContractId' -ErrorAction SilentlyContinue | Where-Object Name -match 'ontact' | ForEach-Object { $_.Name; Get-ChildItem "$($_.PSPath)\PackageId" -ErrorAction SilentlyContinue | ForEach-Object Name }
"== services"; Get-Service UserDataSvc*, UnistoreSvc*, PimIndexMaintenanceSvc* -ErrorAction SilentlyContinue | Format-Table Name, Status, StartType -AutoSize
"== Windows Contacts (IContactManager)"
Test-Path "$env:ProgramFiles\Common Files\System\wab32.dll"; Test-Path "$env:ProgramFiles\Windows Mail\wab.exe"; Test-Path "$env:USERPROFILE\Contacts"
$shell = New-Object -ComObject Shell.Application; "shell:contacts -> $($shell.NameSpace('shell:contacts').Self.Path)"; "shell:my pictures -> $($shell.NameSpace('shell:my pictures').Self.Path)"
cmd /c assoc .contact; cmd /c assoc .vcf; cmd /c ftype vcard_wab_auto_file
try { $t = [Type]::GetTypeFromCLSID('7165c8ab-af88-42bd-86fd-5310b4285a02'); $m = [Activator]::CreateInstance($t); "ContactManager CLSID: $m" } catch { "ContactManager CLSID: $_" }
$form.Close()
