# P149 and P150 on Windows with a choice made in the file dialog. The sweep only opens and closes it.
# Everything chosen is made here: three images, a .contact in this user's Contacts folder and a vCard file,
# all with invented people. For CI only.
#   -App149 PATH -App150 PATH [-Out FOLDER]
#
# 在 Windows 上於檔案對話框中真的做出選擇的 P149 與 P150;sweep 只開啟並關閉它。被選擇的一切都在這裡產生：三張圖片、這個使用者「連絡人」資料夾中的
# 一個 .contact,以及一個 vCard 檔，全是虛構的人。僅供 CI 使用。
param([string]$App149, [string]$App150, [string]$Out = 'testapp/output/p149-p150')
if ($env:CI -ne 'true') { 'for CI only'; exit 2 }
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$support = (Resolve-Path 'testapp/test_support').Path
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace Scui -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(System.IntPtr window, System.Text.StringBuilder name, int size);
'@
$script:failures = 0
function Save-Screen([string]$name) {
    $title = New-Object Text.StringBuilder 256
    [void][Scui.Native]::GetWindowTextW([Scui.Native]::GetForegroundWindow(), $title, 256)
    "in front: $title"
    $bounds = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $image = New-Object Drawing.Bitmap $bounds.Width, $bounds.Height
    try { [Drawing.Graphics]::FromImage($image).CopyFromScreen(0, 0, 0, 0, $image.Size); $image.Save("$Out\$name.png") } catch { "no screenshot: $_" }
}
function Read-Log([string]$log) {
    $stream = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
    try { (New-Object IO.StreamReader $stream).ReadToEnd() -split "`r?`n" } finally { $stream.Dispose() }
}
function Wait-Log([string]$log, [string]$pattern, [int]$seconds) {
    for ($i = 0; $i -lt $seconds * 5; $i++) {
        if ((Read-Log $log) -match $pattern) { return }
        Start-Sleep -Milliseconds 200
    }
    "no $pattern in $seconds s"
}
# `$typed` has one entry for each picker: keys for SendKeys, sent in turn with a pause.
# `$typed` 每個選擇器一項：給 SendKeys 的按鍵，依序送出，中間停頓。
function Test-App([string]$name, [string]$app, [string]$exe, [string]$steps, [object[]]$typed, [string]$expected) {
    "== ${name}: $steps"
    $log = "$Out\$name.log"
    New-Item -ItemType Directory -Force "$Out\$name" | Out-Null
    $env:SCUI_DEBUG_EVENTS_DIR = "$Out\$name"
    New-Item -ItemType File -Force $log | Out-Null
    $actions = (Resolve-Path "testapp/actions/win/$app-2-hold.actions").Path  # opens at (32, 32) / 開在 (32, 32)
    $process = Start-Process -FilePath (Resolve-Path $exe) -ArgumentList "-$($app.ToLower()) $steps -actionfile `"$actions`"" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
    $number = 0
    foreach ($keys in $typed) {
        $number++
        Wait-Log $log "$app (ASKING $number |PASS|FAIL)" 40
        Start-Sleep -Seconds 2
        Save-Screen "$name-$number"; $step = 0
        foreach ($text in $keys) { [Windows.Forms.SendKeys]::SendWait($text); Start-Sleep -Milliseconds 1500; $step++; Save-Screen "$name-$number-step$step" }
        # Every key is photographed: the message that refuses a third photo is up for one of them. / 每個按鍵後都拍照：拒絕第三張照片的訊息只在其中一個之後出現。
    }
    Wait-Log $log "$app (PASS|FAIL)" 60
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    $lines = Read-Log $log
    $lines | Where-Object { $_ -match "^$app " }
    if ($lines -match $expected) { "ok: $name has: $expected" }
    else { "::error::$name lacks: $expected"; $script:failures++; Get-Content "$log.err" | Select-Object -Last 20 }
}
if ($App149) {
    $pictures = [Environment]::GetFolderPath('MyPictures')
    python -I "$support/make_p149_photos.py" $pictures
    'not a photo' | Set-Content "$pictures\note.txt"
    $three = '"p149-orange.png" "p149-teal.png" "p149-large.png"{ENTER}'
    Test-App 'p149-choose' P149 $App149 'one=640x480,one=4000x3000,several=640x480+800x600+4000x3000,cancelled' `
        @(@("$pictures\p149-orange.png{ENTER}"), @("$pictures\p149-large.png{ENTER}"), @("$pictures{ENTER}", $three), @('{ESC}')) 'P149 PASS'
    # Three where two are allowed: refused with a message, and then closed by hand.
    # 只允許兩張卻選了三張：以訊息拒絕，然後以手動關閉。
    Test-App 'p149-too-many' P149 $App149 'two' @(, @("$pictures{ENTER}", $three, '{ENTER}', '{ESC}')) 'P149 PASS'
    Test-App 'p149-wrong' P149 $App149 'one=800x600' @(, @("$pictures\p149-orange.png{ENTER}")) 'P149 FAIL .*640x480'
}
if ($App150) {
    $contacts = "$env:USERPROFILE\Contacts"
    New-Item -ItemType Directory -Force $contacts | Out-Null
    @'
<?xml version="1.0" encoding="UTF-8"?>
<c:contact c:Version="1" xmlns:c="http://schemas.microsoft.com/Contact" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<c:EmailAddressCollection><c:EmailAddress c:ElementID="1"><c:Type>SMTP</c:Type><c:Address>aurelia@example.com</c:Address></c:EmailAddress></c:EmailAddressCollection>
<c:NameCollection><c:Name c:ElementID="2"><c:FormattedName>Aurelia Testperson</c:FormattedName><c:FamilyName>Testperson</c:FamilyName><c:GivenName>Aurelia</c:GivenName></c:Name></c:NameCollection>
<c:PhoneNumberCollection><c:PhoneNumber c:ElementID="3"><c:Number>+1 555 0100</c:Number><c:LabelCollection><c:Label>Voice</c:Label><c:Label>Personal</c:Label></c:LabelCollection></c:PhoneNumber></c:PhoneNumberCollection>
</c:contact>
'@ | Set-Content -Encoding utf8 "$contacts\Aurelia Testperson.contact"
    Copy-Item "$support/p150_contacts.vcf" $contacts
    'no contact' | Set-Content "$contacts\empty.vcf"
    $aurelia = 'Aurelia_Testperson/15550100/aurelia@example.com'
    $bartolo = 'Bartolo_Testperson/15550101/bartolo@example.com'
    # The vCard file holds three people: a list of them follows. / vCard 檔中有三個人：接著會出現他們的清單。
    Test-App 'p150-choose' P150 $App150 "one=$aurelia,one=$bartolo,several=$aurelia+$bartolo,failed,cancelled" `
        @(@('Aurelia Testperson.contact{ENTER}'), @('p150_contacts.vcf{ENTER}', 'b', '{ENTER}'),
          @('p150_contacts.vcf{ENTER}', '{HOME}', '+{DOWN}', '{ENTER}'), @('empty.vcf{ENTER}'), @('{ESC}')) 'P150 PASS'
    Test-App 'p150-wrong' P150 $App150 "one=$bartolo" @(, @('Aurelia Testperson.contact{ENTER}')) 'P150 FAIL .*Aurelia'
}
exit [int]($script:failures -gt 0)
