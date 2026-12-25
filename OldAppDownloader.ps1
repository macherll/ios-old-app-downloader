# 旧版应用下载助手（单窗口整合版）
# 依赖：同目录 ipatool.exe（majd/ipatool v2.8.3）
# 用法：双击 启动.cmd，或 powershell -ExecutionPolicy Bypass -File OldAppDownloader.ps1
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

# 单实例：已经有窗口在运行时，把旧窗口调到前台并退出本次启动
$Script:SingleInstanceMutex = $null
$createdNew = $false
$Script:SingleInstanceMutex = New-Object System.Threading.Mutex($true, 'Local\OldAppDownloader_SingleInstance', [ref]$createdNew)
if (-not $createdNew) {
    try {
        Add-Type @'
using System; using System.Runtime.InteropServices;
public class Win32Activate {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
}
'@
        $old = Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq '旧版应用下载助手' } | Select-Object -First 1
        if ($old -and $old.MainWindowHandle -ne 0) {
            if ([Win32Activate]::IsIconic($old.MainWindowHandle)) { [Win32Activate]::ShowWindow($old.MainWindowHandle, 9) | Out-Null }
            [Win32Activate]::SetForegroundWindow($old.MainWindowHandle) | Out-Null
        } else {
            [System.Windows.Forms.MessageBox]::Show('旧版应用下载助手已经在运行。', '旧版应用下载助手') | Out-Null
        }
    } catch { }
    exit
}

$Script:ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script:Ipatool     = Join-Path $Script:ScriptDir 'ipatool.exe'
$Script:StateHome   = Join-Path $Script:ScriptDir '.state'
$Script:DownloadDir = Join-Path $Script:ScriptDir '下载'
$Script:PassFile    = Join-Path $Script:StateHome 'passphrase.bin'
# ipatool 登录要下载/解压 Apple 的 macOS 系统组件，会用到 TEMP 和 %LOCALAPPDATA%；
# 统一改到程序自己的目录，避免系统临时目录权限问题，也方便整个文件夹搬走。
$Script:TmpDir      = Join-Path $Script:StateHome 'tmp'
$Script:CacheRoot   = Join-Path $Script:StateHome 'localappdata'
$Script:UA          = 'iTunes/12.6.5 (Windows; Microsoft Windows 10.0; x64) AppleWebKit/7604.500.1 (dt:2)'
$Script:Pass        = $null
$Script:CurrentApp  = $null

# 商店区域：Code 用于 iTunes Search/Lookup 的 country 参数；
# StoreFront 是 viewSoftware 页面接口的商店 ID，Suffix 是实测可用的平台后缀。
$Script:Regions = @(
    @{ Name = '中国大陆'; Code = 'cn'; StoreFront = '143465'; Suffix = '19,29' },
    @{ Name = '美国';     Code = 'us'; StoreFront = '143441'; Suffix = '19,29' },
    @{ Name = '中国香港'; Code = 'hk'; StoreFront = '143463'; Suffix = '2,29' },
    @{ Name = '中国台湾'; Code = 'tw'; StoreFront = '143470'; Suffix = '2,29' },
    @{ Name = '日本';     Code = 'jp'; StoreFront = '143462'; Suffix = '1,29' },
    @{ Name = '韩国';     Code = 'kr'; StoreFront = '143466'; Suffix = '2,29' },
    @{ Name = '新加坡';   Code = 'sg'; StoreFront = '143464'; Suffix = '19,29' },
    @{ Name = '英国';     Code = 'gb'; StoreFront = '143444'; Suffix = '2,29' },
    @{ Name = '德国';     Code = 'de'; StoreFront = '143443'; Suffix = '2,29' },
    @{ Name = '法国';     Code = 'fr'; StoreFront = '143442'; Suffix = '2,29' },
    @{ Name = '加拿大';   Code = 'ca'; StoreFront = '143455'; Suffix = '0,29' },
    @{ Name = '澳大利亚'; Code = 'au'; StoreFront = '143460'; Suffix = '2,29' }
)
$Script:Region = $Script:Regions[0]

New-Item -ItemType Directory -Force -Path $Script:StateHome   | Out-Null
New-Item -ItemType Directory -Force -Path $Script:DownloadDir | Out-Null
New-Item -ItemType Directory -Force -Path $Script:TmpDir      | Out-Null
New-Item -ItemType Directory -Force -Path $Script:CacheRoot   | Out-Null
# 清理上次被中断留下的解压工作区
Get-ChildItem -LiteralPath $Script:TmpDir -Filter 'ipatool-macos-*' -Directory -ErrorAction SilentlyContinue |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

if (-not (Test-Path -LiteralPath $Script:Ipatool)) {
    [System.Windows.Forms.MessageBox]::Show("缺少 ipatool.exe，请把它放在：`n$Script:ScriptDir", '旧版应用下载助手') | Out-Null
    exit 1
}

# ---------------------------------------------------------------- 基础工具

function Get-KeychainPassphrase {
    if (Test-Path -LiteralPath $Script:PassFile) {
        try {
            $b = [System.IO.File]::ReadAllBytes($Script:PassFile)
            $p = [System.Security.Cryptography.ProtectedData]::Unprotect($b, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
            return [System.Text.Encoding]::UTF8.GetString($p)
        } catch {
            # 换机器/换用户后 DPAPI 解不开，重新生成（需要重新登录一次）
        }
    }
    $new = ([guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')).Substring(0, 32)
    $b = [System.Text.Encoding]::UTF8.GetBytes($new)
    $enc = [System.Security.Cryptography.ProtectedData]::Protect($b, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    [System.IO.File]::WriteAllBytes($Script:PassFile, $enc)
    return $new
}

function Get-SystemProxyUrl {
    try {
        $s = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($s.ProxyEnable -ne 1 -or -not $s.ProxyServer) { return $null }
        $srv = [string]$s.ProxyServer
        if ($srv -match '=') {
            foreach ($part in ($srv -split ';')) {
                if ($part -match '^(https?)=(.+)$') { $srv = $Matches[2]; if ($Matches[1] -eq 'https') { break } }
            }
        }
        if ($srv -notmatch '^https?://') { $srv = 'http://' + $srv }
        return $srv
    } catch { return $null }
}

function Quote-Arg([string]$a) {
    if ($a -match '[\s"]') { return '"' + ($a -replace '"', '\"') + '"' }
    return $a
}

function Invoke-Ipatool {
    param(
        [string[]]$Arguments,
        [string]$ProgressFile,
        [System.Windows.Forms.Label]$ProgressLabel,
        [string]$ProgressPrefix,
        [string[]]$ProgressDir
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Script:Ipatool
    $psi.Arguments = ($Arguments | ForEach-Object { Quote-Arg ([string]$_) }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $Script:ScriptDir
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    # 独立状态目录：避免与其它工具的 %USERPROFILE%\.ipatool 互相锁文件
    $psi.EnvironmentVariables['HOMEDRIVE'] = 'C:'
    $psi.EnvironmentVariables['HOMEPATH'] = $Script:StateHome.Substring(2)
    $psi.EnvironmentVariables['TEMP'] = $Script:TmpDir
    $psi.EnvironmentVariables['TMP'] = $Script:TmpDir
    $psi.EnvironmentVariables['LOCALAPPDATA'] = $Script:CacheRoot
    if ($Script:UseProxy) {
        $proxy = Get-SystemProxyUrl
        if ($proxy) {
            $psi.EnvironmentVariables['HTTP_PROXY'] = $proxy
            $psi.EnvironmentVariables['HTTPS_PROXY'] = $proxy
            $psi.EnvironmentVariables['ALL_PROXY'] = $proxy
        }
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    while (-not $p.WaitForExit(200)) {
        [System.Windows.Forms.Application]::DoEvents()
        if ($ProgressFile -and $ProgressLabel) {
            try {
                $len = (Get-Item -LiteralPath $ProgressFile -ErrorAction Stop).Length
                $ProgressLabel.Text = ('{0}… {1:N1} MB' -f $ProgressPrefix, ($len / 1MB))
            } catch { }
        }
        if ($ProgressDir -and $ProgressLabel) {
            $sum = 0
            foreach ($d in $ProgressDir) {
                if (Test-Path -LiteralPath $d) {
                    try { $sum += [long]((Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) } catch { }
                }
            }
            if ($sum -gt 0) { $ProgressLabel.Text = ('{0}… 已下载/解压 {1:N0} MB' -f $ProgressPrefix, ($sum / 1MB)) }
        }
        if ($ProgressPrefix -and $ProgressLabel -and -not $ProgressFile -and -not $ProgressDir) {
            $ProgressLabel.Text = ('{0}… {1}s' -f $ProgressPrefix, [int]$sw.Elapsed.TotalSeconds)
        }
    }
    $p.WaitForExit()
    $out = $outTask.Result
    $err = $errTask.Result
    return [pscustomobject]@{ ExitCode = $p.ExitCode; Out = $out; Err = $err; All = ($out + "`n" + $err) }
}

function Get-IpatoolJson([string]$text) {
    $lines = $text -split "`r?`n"
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $l = $lines[$i].Trim()
        if ($l.StartsWith('{')) {
            try { return ($l | ConvertFrom-Json) } catch { }
        }
    }
    return $null
}

function Get-IpatoolError($res) {
    $j = Get-IpatoolJson $res.All
    if ($j) {
        if ($j.error) { return [string]$j.error }
        if ($j.message) { return [string]$j.message }
    }
    $txt = ($res.Err + "`n" + $res.Out).Trim()
    if ($txt.Length -gt 600) { $txt = $txt.Substring(0, 600) + '…' }
    return $txt
}

function Log([string]$m) {
    if ($null -eq $txtLog) { return }
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m
    $txtLog.AppendText($line + "`r`n")
    $txtLog.SelectionStart = $txtLog.TextLength
    $txtLog.ScrollToCaret()
}

function Set-Busy([bool]$busy) {
    foreach ($b in @($btnQuery, $btnDownload, $btnLogin, $btnITunes)) { if ($b) { $b.Enabled = -not $busy } }
    [System.Windows.Forms.Application]::DoEvents()
}

# ---------------------------------------------------------------- 账号

function Test-Account {
    $res = Invoke-Ipatool @('auth', 'info', '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
    $j = Get-IpatoolJson $res.All
    if ($j -and $j.success) { return $j }
    return $null
}

function Invoke-Login {
    param([string]$Email, [string]$Password, [string]$AuthCode)
    $a = @('auth', 'login', '-e', $Email, '-p', $Password, '--keychain-passphrase', $Script:Pass, '--non-interactive', '--format', 'json')
    if ($AuthCode) { $a += @('--auth-code', $AuthCode) }
    Log '正在登录 Apple ID（首次会按需读取 Apple 系统组件，之后走缓存）…'
    $lbl = $lblStatus
    if ($lbl) { $lbl.Text = '登录中…' }
    $res = Invoke-Ipatool -Arguments $a -ProgressLabel $lbl -ProgressPrefix '登录中' -ProgressDir @($Script:TmpDir, (Join-Path $Script:CacheRoot 'ipatool'))
    if ($lbl) { $lbl.Text = '就绪' }
    try {
        $line = '[{0}] email={1} authCode={2} result={3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Email, $(if ($AuthCode) { 'yes' } else { 'no' }), (($res.All -replace '\s+', ' ').Trim())
        Add-Content -LiteralPath (Join-Path $Script:StateHome 'login.log') -Value $line -Encoding UTF8
    } catch { }
    $j = Get-IpatoolJson $res.All
    if ($j -and $j.success) { return @{ Ok = $true } }
    if ($res.All -match '2FA code is required') { return @{ Ok = $false; Need2FA = $true; Message = '需要双重认证验证码' } }
    return @{ Ok = $false; Message = (Get-IpatoolError $res) }
}

function Show-LoginDialog {
    param([string]$PrefillEmail = '')
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '登录 Apple ID（仅首次需要）'
    $dlg.ClientSize = New-Object System.Drawing.Size(430, 270)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.TopMost = $true
    $dlg.Font = $form.Font

    $mk = {
        param($text, $y, $pw)
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $text; $l.Location = New-Object System.Drawing.Point(16, ($y + 3)); $l.AutoSize = $true
        $t = New-Object System.Windows.Forms.TextBox
        $t.Location = New-Object System.Drawing.Point(120, $y); $t.Size = New-Object System.Drawing.Size(290, 24)
        if ($pw) { $t.UseSystemPasswordChar = $true }
        $dlg.Controls.Add($l); $dlg.Controls.Add($t)
        return $t
    }
    $tbEmail = & $mk 'Apple ID：' 16 $false
    if ($PrefillEmail) { $tbEmail.Text = $PrefillEmail }
    $tbPass  = & $mk '密码：' 52 $true
    $tbCode  = & $mk '2FA 验证码（可选）：' 88 $false
    $tbCode.MaxLength = 6
    $tbCode.Add_KeyPress({ param($s, $e) if ($e.KeyChar -notmatch '[0-9]' -and -not [char]::IsControl($e.KeyChar)) { $e.Handled = $true } })
    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Text = "密码只用于这一次登录，不会保存；本地只保存登录态。`r`n密码输错次数过多会被 Apple 安全封禁：请先确认账号和密码，别反复试。`r`n首次登录会按需读取 Apple 系统组件（一次性，缓存约 95 MB，之后不再读取）。"
    $lblHint.Location = New-Object System.Drawing.Point(16, 124); $lblHint.AutoSize = $true
    $dlg.Controls.Add($lblHint)

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = '登录'; $btnOk.Location = New-Object System.Drawing.Point(220, 224); $btnOk.Size = New-Object System.Drawing.Size(90, 30)
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = '取消'; $btnCancel.Location = New-Object System.Drawing.Point(320, 224); $btnCancel.Size = New-Object System.Drawing.Size(90, 30)
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.Controls.Add($btnOk); $dlg.Controls.Add($btnCancel)
    $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCancel

    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return $false }

    $email = $tbEmail.Text.Trim(); $pwd = $tbPass.Text; $code = $tbCode.Text.Trim()
    if (-not $email -or -not $pwd) {
        [System.Windows.Forms.MessageBox]::Show('请填写 Apple ID 和密码。', '登录') | Out-Null
        return $false
    }
    $r = Invoke-Login -Email $email -Password $pwd -AuthCode $code
    if ($r.Need2FA -and -not $code) {
        $code = Show-2FADialog
        if ($code) { $r = Invoke-Login -Email $email -Password $pwd -AuthCode $code }
    }
    if ($r.Ok) {
        Log "登录成功：$email"
        $lblAccount.Text = "账号：$email（已登录）"
        return $true
    }
    [System.Windows.Forms.MessageBox]::Show("登录失败：`n$($r.Message)`n`n注意：连续输错密码会被 Apple 安全封禁，请确认账号和密码后再试。", '登录') | Out-Null
    return $false
}

function Show-2FADialog {
    $d = New-Object System.Windows.Forms.Form
    $d.Text = '双重认证'
    $d.ClientSize = New-Object System.Drawing.Size(360, 170)
    $d.StartPosition = 'CenterParent'
    $d.FormBorderStyle = 'FixedDialog'
    $d.MaximizeBox = $false
    $d.MinimizeBox = $false
    $d.TopMost = $true
    $d.Font = $form.Font

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = '请输入发送到受信任设备的 6 位验证码：'
    $lbl.Location = New-Object System.Drawing.Point(16, 16); $lbl.AutoSize = $true
    $d.Controls.Add($lbl)

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Location = New-Object System.Drawing.Point(16, 46); $tb.Size = New-Object System.Drawing.Size(320, 30)
    $tb.Font = New-Object System.Drawing.Font('Consolas', 16)
    $tb.MaxLength = 6
    $tb.TextAlign = 'Center'
    $tb.Add_KeyPress({ param($s, $e) if ($e.KeyChar -notmatch '[0-9]' -and -not [char]::IsControl($e.KeyChar)) { $e.Handled = $true } })
    $d.Controls.Add($tb)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '确定'; $ok.Location = New-Object System.Drawing.Point(160, 120); $ok.Size = New-Object System.Drawing.Size(85, 30)
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'; $cancel.Location = New-Object System.Drawing.Point(251, 120); $cancel.Size = New-Object System.Drawing.Size(85, 30)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $d.Controls.Add($ok); $d.Controls.Add($cancel)
    $d.AcceptButton = $ok; $d.CancelButton = $cancel

    if ($d.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return '' }
    return $tb.Text.Trim()
}

function Ensure-Account {
    $j = Test-Account
    if ($j) {
        $lblAccount.Text = "账号：$($j.email)（已登录）"
        return $true
    }
    $lblAccount.Text = '账号：未登录'
    return (Show-LoginDialog)
}

function Reset-AccountState {
    try { $null = Invoke-Ipatool @('auth', 'revoke', '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) } catch { }
    foreach ($p in @((Join-Path $Script:StateHome '.ipatool'), (Join-Path $Script:CacheRoot 'ipatool'))) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    Remove-Item -LiteralPath $Script:PassFile -Force -ErrorAction SilentlyContinue
    $Script:Pass = Get-KeychainPassphrase
}

function Switch-Account {
    $j = Test-Account
    $cur = if ($j) { $j.email } else { '未登录' }
    $ans = [System.Windows.Forms.MessageBox]::Show("当前登录：$cur`n`n要切换 Apple ID 吗？会清除本机当前的登录信息（cookies、密钥、缓存）。", '切换 Apple ID', 'YesNo', 'Question')
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Reset-AccountState
    $lblAccount.Text = '账号：未登录'
    Log '已清除旧账号登录信息，请在弹窗里登录新账号。'
    $prefill = ''
    try {
        $pf = Join-Path $Script:StateHome 'switch-email.txt'
        if (Test-Path -LiteralPath $pf) { $prefill = (Get-Content -LiteralPath $pf -Raw).Trim() }
    } catch { }
    [void](Show-LoginDialog -PrefillEmail $prefill)
}

function Clear-LoginInfo {
    $ans = [System.Windows.Forms.MessageBox]::Show("将退出登录并删除本机保存的登录信息（.state 下的 cookies、密钥、缓存）。`n`n注意：下载目录里的 IPA 不会被删除；IPA 里的 iTunesMetadata.plist 可能仍含你的 Apple ID 邮箱，发送前请用「已下载 IPA 处理…」→「清除账号信息」处理。`n`n继续？", '清除登录信息', 'YesNo', 'Warning')
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Reset-AccountState
    Get-ChildItem -LiteralPath $Script:StateHome -Filter 'versions-*.json' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $lblAccount.Text = '账号：未登录'
    Log '已清除本机登录信息（cookies / 密钥 / 缓存）。'
    [System.Windows.Forms.MessageBox]::Show('已清除。', '清除登录信息') | Out-Null
}

# ---------------------------------------------------------------- App Store 数据

function Resolve-AppId([string]$q) {
    if ($q -match 'id(\d{6,})') { return [long]$Matches[1] }
    if ($q -match '^(\d{6,})$') { return [long]$q }
    Log "按名称搜索（$($Script:Region.Name) $($Script:Region.Code)）：$q"
    $url = 'https://itunes.apple.com/search?term=' + [uri]::EscapeDataString($q) + "&country=$($Script:Region.Code)&entity=software&limit=12"
    $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 30
    $j = $r.Content | ConvertFrom-Json
    if ($j.resultCount -eq 0) { Log "没有搜索到：$q"; return $null }
    $results = @($j.results)
    if ($results.Count -eq 1) {
        Log "匹配到：$($results[0].trackName)（App ID $($results[0].trackId)）"
        return [long]$results[0].trackId
    }
    return (Show-AppPicker $results)
}

function Show-AppPicker($results) {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '选择要下载的应用'
    $dlg.ClientSize = New-Object System.Drawing.Size(520, 380)
    $dlg.StartPosition = 'CenterParent'
    $dlg.TopMost = $true
    $dlg.Font = $form.Font
    $lb = New-Object System.Windows.Forms.ListBox
    $lb.Location = New-Object System.Drawing.Point(12, 12); $lb.Size = New-Object System.Drawing.Size(496, 310)
    foreach ($r in $results) { [void]$lb.Items.Add(('{0}   [v{1}]  App ID {2}' -f $r.trackName, $r.version, $r.trackId)) }
    $lb.SelectedIndex = 0
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '确定'; $ok.Location = New-Object System.Drawing.Point(318, 334); $ok.Size = New-Object System.Drawing.Size(90, 30)
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'; $cancel.Location = New-Object System.Drawing.Point(418, 334); $cancel.Size = New-Object System.Drawing.Size(90, 30)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.Controls.Add($lb); $dlg.Controls.Add($ok); $dlg.Controls.Add($cancel)
    $dlg.AcceptButton = $ok; $dlg.CancelButton = $cancel
    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
    if ($lb.SelectedIndex -lt 0) { return $null }
    return [long]$results[$lb.SelectedIndex].trackId
}

function Get-AppInfo([long]$appId) {
    try {
        $r = Invoke-WebRequest -Uri "https://itunes.apple.com/lookup?id=$appId&country=$($Script:Region.Code)" -UseBasicParsing -TimeoutSec 30
        $j = $r.Content | ConvertFrom-Json
        if ($j.resultCount -gt 0) { return $j.results[0] }
    } catch { Log "lookup 失败：$($_.Exception.Message)" }
    return $null
}

function Get-VersionHistory([long]$appId) {
    # 不同区域的商店前缀后缀不一样，先用区域表里的后缀，失败再试其它已知后缀
    $cands = @($Script:Region.Suffix, '19,29', '1,29', '2,29', '0,29', '19,32', '1,32', '2,32') | Select-Object -Unique
    $lastErr = ''
    foreach ($suf in $cands) {
        $headers = @{
            'X-Apple-Store-Front' = "$($Script:Region.StoreFront)-$suf"
            'X-Apple-Client-Info' = $Script:UA
            'User-Agent'          = $Script:UA
        }
        try {
            $r = Invoke-WebRequest -Uri "https://itunes.apple.com/WebObjects/MZStore.woa/wa/viewSoftware?id=$appId&mt=8" -UseBasicParsing -Headers $headers -TimeoutSec 30
        } catch {
            $lastErr = $_.Exception.Message
            continue
        }
        $raw = [string]$r.Content
        if (-not $raw.TrimStart().StartsWith('{')) { $lastErr = '响应不是 JSON（该区域商店可能没有这个 App）'; continue }
        try { $j = $raw | ConvertFrom-Json } catch { $lastErr = '响应解析失败'; continue }
        $hist = @()
        if ($j.pageData -and $j.pageData.versionHistory) { $hist = @($j.pageData.versionHistory) }
        $curExt = $null; $available = $false
        try {
            $node = $j.storePlatformData.'product-dv'.results.PSObject.Properties[[string]$appId]
            if ($node -and $node.Value) {
                $available = $true
                foreach ($o in @($node.Value.offers)) {
                    if ($o -and $o.version -and $o.version.externalId) { $curExt = [string]$o.version.externalId; break }
                }
                if (-not $curExt -and $raw -match '"version":\{"display":"[^"]*","externalId":(\d+)\}') { $curExt = $Matches[1] }
            }
        } catch { }
        if (-not $available) {
            return @{ History = @(); CurrentExternalId = $null; Available = $false; Message = "「$($Script:Region.Name)」商店里没有这个 App" }
        }
        return @{ History = $hist; CurrentExternalId = $curExt; Available = $true; Message = '' }
    }
    return @{ History = @(); CurrentExternalId = $null; Available = $false; Message = "取不到版本历史：$lastErr" }
}

function Get-VersionNames([long]$appId) {
    # 用定制版 ipatool 的 list-version-names：逐个版本取 App Store 元数据里的
    # bundleShortVersionString，拿到全部版本的版本号（不下载安装包）
    $cacheFile = Join-Path $Script:StateHome ("versions-$appId.json")
    if (Test-Path -LiteralPath $cacheFile) {
        try {
            $c = Get-Content -LiteralPath $cacheFile -Raw | ConvertFrom-Json
            if ($c.savedAt -and ((Get-Date) - [datetime]$c.savedAt).TotalHours -lt 12) { return @($c.versions) }
        } catch { }
    }
    Log '正在获取全部版本号（逐个查询，约 1 分钟）…'
    $lbl = $lblStatus
    if ($lbl) { $lbl.Text = '获取版本号中…' }
    $res = Invoke-Ipatool -Arguments @('list-version-names', '-i', "$appId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass) -ProgressLabel $lbl -ProgressPrefix '获取版本号'
    if ($lbl) { $lbl.Text = '就绪' }
    $j = Get-IpatoolJson $res.All
    if (-not ($j -and $j.success)) { Log "获取版本号失败：$(Get-IpatoolError $res)"; return $null }
    $versions = @($j.versions)
    try { @{ savedAt = (Get-Date).ToString('o'); versions = $versions } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $cacheFile -Encoding UTF8 } catch { }
    return $versions
}

function Load-Versions([long]$appId) {
    $lblApp.Text = '应用：加载中…'
    $lvVersions.Items.Clear()
    $Script:CurrentApp = $null

    $info = Get-AppInfo $appId
    $name = if ($info) { [string]$info.trackName } else { "App $appId" }
    $price = 0
    if ($info -and $info.price) { $price = [double]$info.price }
    $Script:CurrentApp = @{ Id = $appId; Name = $name; Price = $price }
    $lblApp.Text = "应用：$name    （App ID: $appId，查询区域：$($Script:Region.Name)）"

    $vh = Get-VersionHistory $appId
    if ($vh.Available -eq $false) { Log "提示：$($vh.Message)（版本号可能显示为「未知」，External ID 仍可下载）" }

    $lvres = Invoke-Ipatool @('list-versions', '-i', "$appId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
    $j = Get-IpatoolJson $lvres.All

    if (-not ($j -and $j.success)) {
        $errText = Get-IpatoolError $lvres
        if ($lvres.All -match 'license') {
            if ($price -eq 0) {
                Log '该 App 还没加入你的账号，正在免费获取授权…'
                $pr = Invoke-Ipatool @('purchase', '-i', "$appId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
                $pj = Get-IpatoolJson $pr.All
                if ($pj -and $pj.success) {
                    $lvres = Invoke-Ipatool @('list-versions', '-i', "$appId", '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
                    $j = Get-IpatoolJson $lvres.All
                } else {
                    Log "获取授权失败：$(Get-IpatoolError $pr)"
                }
            } else {
                Log '该 App 是付费应用且不在你的账号名下：请先在 App Store 里购买，再回来查询。'
            }
        }
        if (-not ($j -and $j.success)) {
            Log "获取版本列表失败：$errText"
            return
        }
    }

    $ids = @($j.externalVersionIdentifiers)
    if ($ids.Count -eq 0) { Log '该 App 没有返回任何历史版本。'; return }
    $hist = @($vh.History)
    if ($hist.Count -eq 0) { Log '提示：页面没有返回版本历史（日期/更新说明会为空），可切换区域后重试。' }

    $histByVersion = @{}
    foreach ($h in $hist) { $histByVersion[[string]$h.versionString] = $h }

    # 全部版本号（External ID → 版本号），失败则退回页面历史对齐
    $verById = @{}
    $names = Get-VersionNames $appId
    if ($names) {
        foreach ($n in $names) { $verById[[string]$n.externalVersionId] = [string]$n.version }
        Log "已获取 $($verById.Count) 个版本的版本号。"
    } else {
        Log '提示：取不到全部版本号，仅用页面上的最近 25 条历史对齐。'
    }

    $reverse = $false
    $idx = -1
    if ($vh.CurrentExternalId) {
        $idx = [Array]::IndexOf($ids, [string]$vh.CurrentExternalId)
        if ($idx -eq ($ids.Count - 1)) { $reverse = $true }
    }

    $order = if ($reverse) { ($ids.Count - 1)..0 } else { 0..($ids.Count - 1) }
    $newestIndex = if ($reverse) { $ids.Count - 1 } else { 0 }
    foreach ($i in $order) {
        $ext = [string]$ids[$i]
        $verStr = '（未知）'
        if ($verById.ContainsKey($ext)) {
            $verStr = $verById[$ext]
        } else {
            # 兜底：按页面历史对齐
            $hi = if ($reverse) { $ids.Count - 1 - $i } else { $i }
            if ($hi -ge 0 -and $hi -lt $hist.Count) { $verStr = [string]$hist[$hi].versionString }
        }
        $dateStr = ''; $notes = ''
        if ($histByVersion.ContainsKey($verStr)) {
            $h = $histByVersion[$verStr]
            try { $dateStr = ([datetime]::Parse([string]$h.releaseDate, [System.Globalization.CultureInfo]::InvariantCulture)).ToLocalTime().ToString('yyyy-MM-dd') } catch { $dateStr = [string]$h.releaseDate }
            $notes = ([string]$h.releaseNotes) -replace '\s+', ' '
            if ($notes.Length -gt 110) { $notes = $notes.Substring(0, 110) + '…' }
        }
        $display = $verStr
        if ($i -eq $newestIndex) { $display = "$verStr （最新）" }
        $item = New-Object System.Windows.Forms.ListViewItem($display)
        [void]$item.SubItems.Add($dateStr)
        [void]$item.SubItems.Add($ext)
        [void]$item.SubItems.Add($notes)
        $item.Tag = @{ Ext = $ext; Version = $verStr }
        [void]$lvVersions.Items.Add($item)
    }
    if ($lvVersions.Items.Count -gt 0) { $lvVersions.Items[0].Selected = $true; $lvVersions.Items[0].Focused = $true }
    Log "共 $($ids.Count) 个历史版本，已列出。双击某一行即可下载。"
    $lblStatus.Text = "就绪：$name 共 $($ids.Count) 个版本"
}

function Start-Download {
    if (-not $Script:CurrentApp) { [System.Windows.Forms.MessageBox]::Show('请先查询应用。') | Out-Null; return }
    if (-not $lvVersions.SelectedItems.Count) { [System.Windows.Forms.MessageBox]::Show('请先在列表中选择一个版本。') | Out-Null; return }
    $it  = $lvVersions.SelectedItems[0]
    $ext = $it.Tag.Ext
    $ver = $it.Tag.Version
    $app = $Script:CurrentApp

    $safe = ($app.Name -replace '[\\/:*?"<>|]', '_').Trim()
    if ($safe.Length -gt 60) { $safe = $safe.Substring(0, 60) }
    $out = Join-Path $Script:DownloadDir ("{0}_{1}_{2}.ipa" -f $safe, $ver, $ext)
    $n = 1
    while (Test-Path -LiteralPath $out) {
        $out = Join-Path $Script:DownloadDir ("{0}_{1}_{2}_{3}.ipa" -f $safe, $ver, $ext, $n)
        $n++
    }
    $a = @('download', '-i', "$($app.Id)", '--external-version-id', $ext, '-o', $out, '--format', 'json', '--non-interactive', '--keychain-passphrase', $Script:Pass)
    if ($app.Price -eq 0) { $a += '--purchase' }

    Set-Busy $true
    $lblStatus.Text = "下载 $ver…"
    Log "开始下载：$($app.Name)  $ver  (External ID $ext)"
    $res = Invoke-Ipatool -Arguments $a -ProgressFile $out -ProgressLabel $lblStatus -ProgressPrefix ("下载 $ver ")
    Set-Busy $false

    $j = Get-IpatoolJson $res.All
    if ($j -and $j.success -and (Test-Path -LiteralPath $out)) {
        try {
            $lblStatus.Text = '重新打包 IPA（修复 ZIP 结构/权限）…'
            [System.Windows.Forms.Application]::DoEvents()
            Repair-IpaZip -IpaPath $out
            Log '已重新打包 IPA（去掉 data descriptor、恢复 Unix 权限位）'
        } catch {
            Log "重新打包失败（保留原始 IPA）：$($_.Exception.Message)"
        }
        $size = (Get-Item -LiteralPath $out).Length
        $mb = [math]::Round($size / 1MB, 1)
        $lblStatus.Text = "完成：$(Split-Path $out -Leaf)（$mb MB）"
        Log "下载完成：$out（$mb MB）"
    } else {
        $lblStatus.Text = '下载失败'
        $msg = Get-IpatoolError $res
        Log "下载失败：$msg"
        [System.Windows.Forms.MessageBox]::Show("下载失败：`n$msg", '下载') | Out-Null
    }
}

if (-not ('IpaPlistTool' -as [type])) {
    Add-Type -Path (Join-Path $Script:ScriptDir 'IpaPlistTool.cs')
}

# ---------------------------------------------------------------- IPA 去更新 / 伪装旧版

function Get-IpaFakeOldBytes {
    param([byte[]]$Bytes)
    if ([IpaPlistTool]::IsBinary($Bytes)) {
        $info = ''
        $new = [IpaPlistTool]::MakeFakeOld($Bytes, [ref]$info)
        return @{ Bytes = $new; Info = $info }
    }
    $text = [Text.Encoding]::UTF8.GetString($Bytes)
    $m = [regex]::Match($text, '(?s)<key>softwareVersionExternalIdentifiers</key>\s*<array>\s*<integer>(\d+)</integer>')
    if (-not $m.Success) { throw 'iTunesMetadata.plist 里没有 softwareVersionExternalIdentifiers 数组' }
    $oldest = $m.Groups[1].Value
    $m2 = [regex]::Match($text, '(?s)(<key>softwareVersionExternalIdentifier</key>\s*<integer>)(\d+)(</integer>)')
    if (-not $m2.Success) { throw 'iTunesMetadata.plist 里没有 softwareVersionExternalIdentifier' }
    $cur = $m2.Groups[2].Value
    $newText = $text.Substring(0, $m2.Groups[2].Index) + $oldest + $text.Substring($m2.Groups[2].Index + $m2.Groups[2].Length)
    return @{ Bytes = [Text.Encoding]::UTF8.GetBytes($newText); Info = "softwareVersionExternalIdentifier $cur -> $oldest" }
}

function Remove-PlistKey {
    param($Dict, [string]$Key)
    $children = @($Dict.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
    for ($i = 0; $i -lt $children.Count - 1; $i++) {
        if ($children[$i].Name -eq 'key' -and $children[$i].InnerText -eq $Key) {
            [void]$Dict.RemoveChild($children[$i + 1])
            [void]$Dict.RemoveChild($children[$i])
            return $true
        }
    }
    return $false
}

function Get-IpaStripAcctBytes {
    param([byte[]]$Bytes)
    if ([IpaPlistTool]::IsBinary($Bytes)) {
        $info = ''
        $new = [IpaPlistTool]::StripAccountInfo($Bytes, [ref]$info)
        return @{ Bytes = $new; Info = $info }
    }
    $text = [Text.Encoding]::UTF8.GetString($Bytes)
    $doc = New-Object System.Xml.XmlDocument
    $doc.XmlResolver = $null
    $doc.PreserveWhitespace = $true
    $doc.LoadXml($text)
    $rootDict = $doc.SelectSingleNode('/plist/dict')
    if (-not $rootDict) { throw 'iTunesMetadata.plist 结构不符合预期' }
    $removed = 0
    foreach ($k in @('appleId', 'apple-id', 'userName')) {
        if (Remove-PlistKey -Dict $rootDict -Key $k) { $removed++ }
    }
    $children = @($rootDict.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
    for ($i = 0; $i -lt $children.Count - 1; $i++) {
        if ($children[$i].Name -eq 'key' -and $children[$i].InnerText -eq 'com.apple.iTunesStore.downloadInfo') {
            $sub = $children[$i + 1]
            if ($sub.Name -eq 'dict' -and (Remove-PlistKey -Dict $sub -Key 'accountInfo')) { $removed++ }
        }
    }
    return @{ Bytes = [Text.Encoding]::UTF8.GetBytes($doc.OuterXml); Info = "移除账号字段 $removed 个" }
}

function Invoke-IpaTransform {
    param([string]$IpaPath, [ValidateSet('deupdate', 'fakeold', 'stripacct')][string]$Mode)
    $dir = Split-Path -Parent $IpaPath
    $base = [IO.Path]::GetFileNameWithoutExtension($IpaPath)
    $base = $base -replace '(_去更新|_伪旧版|_清账号)(_\d+)?$', ''
    $suffix = if ($Mode -eq 'deupdate') { '_去更新' } elseif ($Mode -eq 'fakeold') { '_伪旧版' } else { '_清账号' }
    $out = Join-Path $dir ($base + $suffix + '.ipa')
    $n = 1
    while (Test-Path -LiteralPath $out) { $out = Join-Path $dir ($base + $suffix + "_$n.ipa"); $n++ }

    $z = [IO.Compression.ZipFile]::OpenRead($IpaPath)
    $attrs = @{}
    try {
        foreach ($e in $z.Entries) { $attrs[$e.FullName] = [uint32]([int64]$e.ExternalAttributes -band [int64]4294967295) }
        $meta = $z.Entries | Where-Object { $_.FullName -eq 'iTunesMetadata.plist' } | Select-Object -First 1
        $newMeta = $null; $info = ''
        if ($Mode -eq 'deupdate') {
            if (-not $meta) { return @{ Ok = $true; Out = $null; Info = '该 IPA 没有 iTunesMetadata.plist，已经是去更新状态' } }
        } else {
            if (-not $meta) { throw '该 IPA 没有 iTunesMetadata.plist，无法处理' }
            $ms = New-Object IO.MemoryStream
            $s = $meta.Open(); $s.CopyTo($ms); $s.Close()
            if ($Mode -eq 'fakeold') { $r = Get-IpaFakeOldBytes -Bytes $ms.ToArray() }
            else { $r = Get-IpaStripAcctBytes -Bytes $ms.ToArray() }
            $newMeta = $r.Bytes; $info = $r.Info
        }
        $d = [IO.Compression.ZipFile]::Open($out, 'Create')
        try {
            foreach ($e in $z.Entries) {
                if ($Mode -eq 'deupdate' -and $e.FullName -eq 'iTunesMetadata.plist') { continue }
                $ne = $d.CreateEntry($e.FullName, [IO.Compression.CompressionLevel]::Fastest)
                if ($e.FullName.EndsWith('/')) { continue }
                $inS = $e.Open(); $outS = $ne.Open()
                try {
                    if ($Mode -ne 'deupdate' -and $e.FullName -eq 'iTunesMetadata.plist') { $outS.Write($newMeta, 0, $newMeta.Length) }
                    else { $inS.CopyTo($outS) }
                } finally { $outS.Close(); $inS.Close() }
            }
        } finally { $d.Dispose() }
    } finally { $z.Dispose() }
    [IpaZip]::PatchCentral($out, $attrs) | Out-Null
    return @{ Ok = $true; Out = $out; Info = $info }
}

# 把 ipatool 下载的 IPA 重新打包成和 iTunes/旧工具一致的 ZIP 结构：
# 无 data descriptor、保留 Unix 权限位（否则 iOS 安装可能失败）
function Repair-IpaZip {
    param([string]$IpaPath)
    $tmp = $IpaPath + '.repack'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    $z = [IO.Compression.ZipFile]::OpenRead($IpaPath)
    $attrs = @{}
    try {
        foreach ($e in $z.Entries) { $attrs[$e.FullName] = [uint32]([int64]$e.ExternalAttributes -band [int64]4294967295) }
        $d = [IO.Compression.ZipFile]::Open($tmp, 'Create')
        try {
            foreach ($e in $z.Entries) {
                $ne = $d.CreateEntry($e.FullName, [IO.Compression.CompressionLevel]::Fastest)
                if ($e.FullName.EndsWith('/')) { continue }
                $inS = $e.Open(); $outS = $ne.Open()
                try { $inS.CopyTo($outS) } finally { $outS.Close(); $inS.Close() }
            }
        } finally { $d.Dispose() }
    } finally { $z.Dispose() }
    [IpaZip]::PatchCentral($tmp, $attrs) | Out-Null
    $check = [IO.Compression.ZipFile]::OpenRead($tmp)
    try {
        $need = @('Payload', 'iTunesMetadata.plist')
        if ($check.Entries.Count -lt 10) { throw '重新打包后的 IPA 条目异常' }
    } finally { $check.Dispose() }
    Remove-Item -LiteralPath $IpaPath -Force
    Move-Item -LiteralPath $tmp -Destination $IpaPath -Force
}

function Show-DownloadedDialog {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '已下载 IPA 处理（去更新提示 / 伪装旧版）'
    $dlg.ClientSize = New-Object System.Drawing.Size(790, 470)
    $dlg.StartPosition = 'CenterParent'
    $dlg.Font = $form.Font
    $dlg.TopMost = $true

    $lv = New-Object System.Windows.Forms.ListView
    $lv.Location = New-Object System.Drawing.Point(12, 12); $lv.Size = New-Object System.Drawing.Size(766, 350)
    $lv.Anchor = 'Top,Bottom,Left,Right'
    $lv.View = [System.Windows.Forms.View]::Details
    $lv.FullRowSelect = $true; $lv.MultiSelect = $false
    [void]$lv.Columns.Add('文件名', 450); [void]$lv.Columns.Add('大小(MB)', 90); [void]$lv.Columns.Add('修改时间', 140)
    $dlg.Controls.Add($lv)

    $lblInfo = New-Object System.Windows.Forms.Label
    $lblInfo.Text = '去更新提示 = 删除 iTunesMetadata.plist；伪装旧版 = 把 iTunesMetadata.plist 的版本 ID 改成该 App 最旧的版本 ID。'
    $lblInfo.Location = New-Object System.Drawing.Point(12, 370); $lblInfo.AutoSize = $true
    $dlg.Controls.Add($lblInfo)

    $Script:DlgState = @{ Form = $dlg; Lv = $lv; Info = $lblInfo }

    $Script:DlgRefresh = {
        $lv = $Script:DlgState.Lv
        $lv.Items.Clear()
        foreach ($f in (Get-ChildItem -LiteralPath $Script:DownloadDir -Filter '*.ipa' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $it = New-Object System.Windows.Forms.ListViewItem($f.Name)
            [void]$it.SubItems.Add(('{0:N1}' -f ($f.Length / 1MB)))
            [void]$it.SubItems.Add($f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
            $it.Tag = $f.FullName
            [void]$lv.Items.Add($it)
        }
    }

    $Script:DlgAct = {
        param([string]$mode)
        $lv = $Script:DlgState.Lv; $dlg = $Script:DlgState.Form; $lblInfo = $Script:DlgState.Info
        if ($lv.SelectedItems.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('请先选中一个 IPA。') | Out-Null; return }
        $path = [string]$lv.SelectedItems[0].Tag
        $what = if ($mode -eq 'deupdate') { '去更新提示' } else { '伪装旧版' }
        try {
            $dlg.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            $lblInfo.Text = '正在处理（大文件需要十几秒）…'
            [System.Windows.Forms.Application]::DoEvents()
            Log "处理：$([IO.Path]::GetFileName($path)) → $what"
            $r = Invoke-IpaTransform -IpaPath $path -Mode $mode
            if ($r.Out) {
                Log "完成：$(Split-Path $r.Out -Leaf)  $($r.Info)"
                [System.Windows.Forms.MessageBox]::Show("完成：`n$(Split-Path $r.Out -Leaf)`n$($r.Info)", '完成') | Out-Null
            } else {
                Log $r.Info
                [System.Windows.Forms.MessageBox]::Show($r.Info, '提示') | Out-Null
            }
            & $Script:DlgRefresh
        } catch {
            Log "处理失败：$($_.Exception.Message)"
            [System.Windows.Forms.MessageBox]::Show("处理失败：`n$($_.Exception.Message)", '出错') | Out-Null
        } finally {
            $dlg.Cursor = [System.Windows.Forms.Cursors]::Default
            $lblInfo.Text = '去更新提示 = 删除 iTunesMetadata.plist；伪装旧版 = 把 iTunesMetadata.plist 的版本 ID 改成该 App 最旧的版本 ID。'
        }
    }

    $mkBtn = {
        param($text, $x, $action)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, 408); $b.Size = New-Object System.Drawing.Size(106, 30)
        $b.Add_Click($action)
        $dlg.Controls.Add($b)
        return $b
    }
    $null = & $mkBtn '去更新提示' 12 { & $Script:DlgAct 'deupdate' }
    $null = & $mkBtn '伪装旧版' 122 { & $Script:DlgAct 'fakeold' }
    $null = & $mkBtn '清除账号信息' 232 { & $Script:DlgAct 'stripacct' }
    $null = & $mkBtn '选择 IPA 文件…' 342 {
        $dlg = $Script:DlgState.Form; $lv = $Script:DlgState.Lv
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Filter = 'IPA 文件 (*.ipa)|*.ipa'
        $ofd.Multiselect = $true
        if ($ofd.ShowDialog($dlg) -eq [System.Windows.Forms.DialogResult]::OK) {
            foreach ($p in $ofd.FileNames) {
                $fi = Get-Item -LiteralPath $p
                $it = New-Object System.Windows.Forms.ListViewItem($fi.Name)
                [void]$it.SubItems.Add(('{0:N1}' -f ($fi.Length / 1MB)))
                [void]$it.SubItems.Add($fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
                $it.Tag = $fi.FullName
                [void]$lv.Items.Add($it)
            }
        }
    }
    $null = & $mkBtn '刷新' 452 { & $Script:DlgRefresh }
    $null = & $mkBtn '打开目录' 562 { Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:DownloadDir }
    $null = & $mkBtn '关闭' 672 { $Script:DlgState.Form.Close() }

    & $Script:DlgRefresh
    [void]$dlg.ShowDialog($form)
}

# ---------------------------------------------------------------- 界面

$form = New-Object System.Windows.Forms.Form
$form.Text = '旧版应用下载助手'
$form.ClientSize = New-Object System.Drawing.Size(954, 660)
$form.MinimumSize = New-Object System.Drawing.Size(880, 600)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$lblQuery = New-Object System.Windows.Forms.Label
$lblQuery.Text = 'App Store 链接 / App ID / 应用名称：'
$lblQuery.Location = New-Object System.Drawing.Point(12, 12); $lblQuery.AutoSize = $true
$form.Controls.Add($lblQuery)

$txtQuery = New-Object System.Windows.Forms.TextBox
$txtQuery.Location = New-Object System.Drawing.Point(12, 34); $txtQuery.Size = New-Object System.Drawing.Size(660, 26)
$txtQuery.Anchor = 'Top,Left,Right'
$txtQuery.Text = ''
$form.Controls.Add($txtQuery)

$btnQuery = New-Object System.Windows.Forms.Button
$btnQuery.Text = '查询版本'; $btnQuery.Location = New-Object System.Drawing.Point(684, 32); $btnQuery.Size = New-Object System.Drawing.Size(120, 30)
$btnQuery.Anchor = 'Top,Right'
$form.Controls.Add($btnQuery)

$btnLogin = New-Object System.Windows.Forms.Button
$btnLogin.Text = '登录 Apple ID'; $btnLogin.Location = New-Object System.Drawing.Point(814, 32); $btnLogin.Size = New-Object System.Drawing.Size(128, 30)
$btnLogin.Anchor = 'Top,Right'
$form.Controls.Add($btnLogin)

$lblAccount = New-Object System.Windows.Forms.Label
$lblAccount.Text = '账号：检查中…'
$lblAccount.Location = New-Object System.Drawing.Point(12, 70); $lblAccount.AutoSize = $true
$lblAccount.Anchor = 'Top,Left'
$form.Controls.Add($lblAccount)

$lblRegion = New-Object System.Windows.Forms.Label
$lblRegion.Text = '商店区域：'
$lblRegion.Location = New-Object System.Drawing.Point(470, 70); $lblRegion.AutoSize = $true
$form.Controls.Add($lblRegion)

$cboRegion = New-Object System.Windows.Forms.ComboBox
$cboRegion.DropDownStyle = 'DropDownList'
$cboRegion.Location = New-Object System.Drawing.Point(545, 66); $cboRegion.Size = New-Object System.Drawing.Size(180, 26)
foreach ($rg in $Script:Regions) { [void]$cboRegion.Items.Add("$($rg.Name) ($($rg.Code))") }
$cboRegion.SelectedIndex = 0
$form.Controls.Add($cboRegion)

$btnClearLogin = New-Object System.Windows.Forms.Button
$btnClearLogin.Text = '清除登录信息'; $btnClearLogin.Location = New-Object System.Drawing.Point(740, 64); $btnClearLogin.Size = New-Object System.Drawing.Size(130, 28)
$btnClearLogin.Anchor = 'Top,Right'
$form.Controls.Add($btnClearLogin)

$lblApp = New-Object System.Windows.Forms.Label
$lblApp.Text = '应用：—'
$lblApp.Location = New-Object System.Drawing.Point(12, 92); $lblApp.AutoSize = $true
$form.Controls.Add($lblApp)

$lvVersions = New-Object System.Windows.Forms.ListView
$lvVersions.Location = New-Object System.Drawing.Point(12, 118); $lvVersions.Size = New-Object System.Drawing.Size(930, 290)
$lvVersions.Anchor = 'Top,Bottom,Left,Right'
$lvVersions.View = [System.Windows.Forms.View]::Details
$lvVersions.FullRowSelect = $true
$lvVersions.MultiSelect = $false
$lvVersions.HideSelection = $false
$lvVersions.GridLines = $true
[void]$lvVersions.Columns.Add('版本号', 150)
[void]$lvVersions.Columns.Add('发布日期', 100)
[void]$lvVersions.Columns.Add('External ID', 120)
[void]$lvVersions.Columns.Add('更新说明', 540)
$form.Controls.Add($lvVersions)

$btnDownload = New-Object System.Windows.Forms.Button
$btnDownload.Text = '下载所选版本'; $btnDownload.Location = New-Object System.Drawing.Point(12, 416); $btnDownload.Size = New-Object System.Drawing.Size(140, 30)
$btnDownload.Anchor = 'Top,Left'
$form.Controls.Add($btnDownload)

$btnOpen = New-Object System.Windows.Forms.Button
$btnOpen.Text = '打开下载目录'; $btnOpen.Location = New-Object System.Drawing.Point(162, 416); $btnOpen.Size = New-Object System.Drawing.Size(140, 30)
$btnOpen.Anchor = 'Top,Left'
$form.Controls.Add($btnOpen)

$btnITunes = New-Object System.Windows.Forms.Button
$btnITunes.Text = '在 iTunes 中打开'; $btnITunes.Location = New-Object System.Drawing.Point(312, 416); $btnITunes.Size = New-Object System.Drawing.Size(150, 30)
$btnITunes.Anchor = 'Top,Left'
$form.Controls.Add($btnITunes)

$btnDownloaded = New-Object System.Windows.Forms.Button
$btnDownloaded.Text = '已下载 IPA 处理…'; $btnDownloaded.Location = New-Object System.Drawing.Point(472, 416); $btnDownloaded.Size = New-Object System.Drawing.Size(156, 30)
$btnDownloaded.Anchor = 'Top,Left'
$form.Controls.Add($btnDownloaded)

$chkProxy = New-Object System.Windows.Forms.CheckBox
$chkProxy.Text = '使用系统代理'; $chkProxy.Location = New-Object System.Drawing.Point(640, 420); $chkProxy.AutoSize = $true
$chkProxy.Checked = $true
$chkProxy.Anchor = 'Top,Left'
$form.Controls.Add($chkProxy)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = '就绪'
$lblStatus.Location = New-Object System.Drawing.Point(12, 454); $lblStatus.AutoSize = $true
$lblStatus.Anchor = 'Top,Left'
$form.Controls.Add($lblStatus)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location = New-Object System.Drawing.Point(12, 478); $txtLog.Size = New-Object System.Drawing.Size(930, 170)
$txtLog.Anchor = 'Bottom,Left,Right'
$txtLog.Multiline = $true; $txtLog.ReadOnly = $true; $txtLog.ScrollBars = 'Vertical'
$form.Controls.Add($txtLog)

# ---------------------------------------------------------------- 事件

$btnQuery.Add_Click({
    try {
        $q = $txtQuery.Text.Trim()
        if (-not $q) { [System.Windows.Forms.MessageBox]::Show('请输入 App Store 链接、App ID 或应用名称。') | Out-Null; return }
        Set-Busy $true
        $lblStatus.Text = '解析中…'
        $appId = Resolve-AppId $q
        if (-not $appId) { $lblStatus.Text = '未找到应用'; return }
        if (-not (Ensure-Account)) { $lblStatus.Text = '未登录'; return }
        Load-Versions $appId
    } catch {
        Log "出错：$($_.Exception.Message)"
        $lblStatus.Text = '出错'
    } finally { Set-Busy $false }
})

$btnDownload.Add_Click({ try { Start-Download } catch { Log "出错：$($_.Exception.Message)" } })
$lvVersions.Add_DoubleClick({ try { Start-Download } catch { Log "出错：$($_.Exception.Message)" } })

$btnOpen.Add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList $Script:DownloadDir })

$btnDownloaded.Add_Click({ Show-DownloadedDialog })

$btnITunes.Add_Click({
    if (-not $Script:CurrentApp) { [System.Windows.Forms.MessageBox]::Show('请先查询应用。') | Out-Null; return }
    $exe = 'C:\Program Files\iTunes\iTunes.exe'
    if (-not (Test-Path -LiteralPath $exe)) { $exe = 'C:\Program Files (x86)\iTunes\iTunes.exe' }
    if (-not (Test-Path -LiteralPath $exe)) { [System.Windows.Forms.MessageBox]::Show('没有找到 iTunes 12.6.5.3。') | Out-Null; return }
    Start-Process -FilePath $exe -ArgumentList "itms://itunes.apple.com/app/id$($Script:CurrentApp.Id)"
})

$btnLogin.Add_Click({
    try {
        $j = Test-Account
        if ($j) { Switch-Account } else { [void](Show-LoginDialog) }
    } catch { Log "出错：$($_.Exception.Message)" }
})

$btnClearLogin.Add_Click({
    try { Clear-LoginInfo } catch { Log "出错：$($_.Exception.Message)" }
})

$form.Add_Shown({
    $Script:Pass = Get-KeychainPassphrase
    $Script:UseProxy = $chkProxy.Checked
    $j = Test-Account
    if ($j) { $lblAccount.Text = "账号：$($j.email)（已登录）"; Log "已登录：$($j.email)" }
    else { $lblAccount.Text = '账号：未登录（查询时会提示登录）'; Log '尚未登录，首次查询会弹出登录窗口。' }
    Log "就绪。ipatool：$Script:Ipatool"
    Log '提示：上方「商店区域」只影响搜索和版本号显示；实际列版本/下载按登录 Apple ID 所属商店区域走。'
})

$cboRegion.Add_SelectedIndexChanged({
    $i = $cboRegion.SelectedIndex
    if ($i -ge 0 -and $i -lt $Script:Regions.Count) {
        $Script:Region = $Script:Regions[$i]
        Log "查询区域切换为：$($Script:Region.Name)（$($Script:Region.Code)）"
    }
})

$chkProxy.Add_CheckedChanged({ $Script:UseProxy = $chkProxy.Checked })

[void]$form.ShowDialog()
