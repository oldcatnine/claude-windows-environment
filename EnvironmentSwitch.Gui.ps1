[CmdletBinding()]
param(
    [switch] $SelfTest,
    [string] $PreviewPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$backend = Join-Path $PSScriptRoot 'EnvironmentSwitch.ps1'
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script:worker = $null

$ink = [Drawing.ColorTranslator]::FromHtml('#192637')
$muted = [Drawing.ColorTranslator]::FromHtml('#536478')
$navy = [Drawing.ColorTranslator]::FromHtml('#142A46')
$blue = [Drawing.ColorTranslator]::FromHtml('#1957A3')
$paper = [Drawing.ColorTranslator]::FromHtml('#F2F5FA')
$rule = [Drawing.ColorTranslator]::FromHtml('#DBE3EE')
$white = [Drawing.Color]::White
$fontName = 'Microsoft YaHei UI'

function New-Label($Parent, [string] $Text, [int] $X, [int] $Y, [int] $Width, [int] $Height,
    [float] $FontSize, [Drawing.Color] $Color, [switch] $Bold) {
    $label = New-Object Windows.Forms.Label
    $weight = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    $label.Font = New-Object Drawing.Font($fontName, $FontSize, $weight)
    $label.ForeColor = $Color
    $label.Text = $Text
    $label.SetBounds($X, $Y, $Width, $Height)
    $Parent.Controls.Add($label)
    return $label
}

function New-Button([string] $Text, [int] $X, [int] $Width, [switch] $Primary) {
    $button = New-Object Windows.Forms.Button
    $button.Text = $Text
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderColor = if ($Primary) { $blue } else { $rule }
    $button.BackColor = if ($Primary) { $blue } else { $white }
    $button.ForeColor = if ($Primary) { $white } else { $ink }
    $button.Font = New-Object Drawing.Font($fontName, 10, [Drawing.FontStyle]::Bold)
    $button.UseVisualStyleBackColor = $false
    $button.Cursor = [Windows.Forms.Cursors]::Hand
    $button.SetBounds($X, 436, $Width, 42)
    $form.Controls.Add($button)
    return $button
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Claude Windows 环境切换'
$form.ClientSize = New-Object Drawing.Size(764, 580)
$form.AutoScaleDimensions = New-Object Drawing.SizeF(96, 96)
$form.AutoScaleMode = 'Dpi'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.BackColor = $paper
$form.Font = New-Object Drawing.Font($fontName, 10)

$header = New-Object Windows.Forms.Panel
$header.BackColor = $navy
$header.SetBounds(0, 0, 764, 122)
$form.Controls.Add($header)
$null = New-Label $header 'Claude Windows 环境切换' 28 19 700 44 23 $white -Bold
$null = New-Label $header '在 Windows 系统级切换时区、显示语言和网卡 DNS' 30 73 700 26 10.5 ([Drawing.Color]::FromArgb(211, 224, 241))

$box = New-Object Windows.Forms.Panel
$box.BackColor = $white
$box.BorderStyle = 'FixedSingle'
$box.SetBounds(28, 146, 708, 269)
$form.Controls.Add($box)
$null = New-Label $box '当前系统设置' 18 13 325 30 13 $ink -Bold
$statusBadge = New-Label $box '正在读取' 442 18 245 23 10 $blue -Bold
$statusBadge.TextAlign = 'TopRight'

$rows = @('系统时区', '当前用户区域格式', 'Windows 显示语言', '物理网卡 IPv4 DNS', '恢复备份')
$rowValues = for ($i = 0; $i -lt $rows.Count; $i++) {
    $top = 54 + 40 * $i
    $line = New-Object Windows.Forms.Panel
    $line.BackColor = $rule
    $line.SetBounds(18, $top - 5, 668, 1)
    $box.Controls.Add($line)
    $null = New-Label $box $rows[$i] 18 ($top + 4) 174 26 10 $muted
    $value = New-Label $box '读取中…' 196 ($top + 4) 490 29 10 $ink
    $value.AutoEllipsis = $true
    $value
}

$applyButton = New-Button '启用全局设置' 28 157 -Primary
$restoreButton = New-Button '恢复原设置' 197 145
$refreshButton = New-Button '刷新状态' 612 124
$activity = New-Label $form '' 30 497 703 27 10 $ink -Bold
$null = New-Label $form 'Windows 显示语言在重新登录后生效。VPN 或 Clash TUN 可能使用自己的 DNS。' 30 537 708 33 9.25 $muted
$details = New-Object Windows.Forms.ToolTip
$details.AutoPopDelay = 12000

function Show-Settings($State) {
    $dnsRows = @($State.WindowsDns | Where-Object { $_ })
    $matches = @($dnsRows | Where-Object { ($_.Effective -join ',') -eq '1.1.1.1,1.0.0.1' })
    $encrypted = @($State.WindowsDoh | Where-Object AutoUpgrade).Count -eq 2
    $active = $State.TimeZone -eq 'Pacific Standard Time' -and $State.Culture -eq 'en-US' -and
        $State.MachineLanguage -eq 'en-US' -and $State.UserDisplayLanguage -eq 'en-US' -and
        $dnsRows.Count -gt 0 -and $matches.Count -eq $dnsRows.Count -and $encrypted
    $statusBadge.Text = if ($active) { '全局设置已启用' }
        elseif ($State.RecoverySaved) { '设置有差异，可恢复' }
        else { '当前为日常设置' }
    $rowValues[0].Text = if ($State.TimeZone -eq 'Pacific Standard Time') { '美国太平洋时间（洛杉矶）' }
        elseif ($State.TimeZone -eq 'China Standard Time') { '中国标准时间（上海）' }
        else { $State.TimeZone }
    $rowValues[1].Text = $State.Culture
    $rowValues[2].Text = if ($State.UserDisplayLanguage) {
        "系统首选 $($State.MachineLanguage)   |   当前用户 $($State.UserDisplayLanguage)"
    } else { "系统首选 $($State.MachineLanguage)   |   当前用户跟随系统" }
    $dnsDescription = @($dnsRows | ForEach-Object {
        $servers = if ($_.Effective.Count) { $_.Effective -join ' / ' } else { '未分配' }
        "$($_.Name)  $servers"
    })
    $rowValues[3].Text = if ($dnsDescription.Count) { $dnsDescription -join '    |    ' } else { '未发现物理网卡' }
    $details.SetToolTip($rowValues[3], (($dnsDescription + "Windows 加密 DNS 自动升级：$(
        if ($encrypted) { '已启用' } else { '未启用' })") -join [Environment]::NewLine))
    $rowValues[4].Text = if ($State.RecoverySaved) { '原设置已保存，可以一键恢复' } else { '启用时会自动保存原设置' }
    $applyButton.Enabled = !$active -or !$State.RecoverySaved
    $restoreButton.Enabled = [bool] $State.RecoverySaved
    $applyButton.BackColor = if ($applyButton.Enabled) { $blue } else { $white }
    $applyButton.ForeColor = if ($applyButton.Enabled) { $white } else { $muted }
    $applyButton.FlatAppearance.BorderColor = if ($applyButton.Enabled) { $blue } else { $rule }
    $restoreButton.BackColor = if ($active -and $restoreButton.Enabled) { $blue } else { $white }
    $restoreButton.ForeColor = if ($active -and $restoreButton.Enabled) { $white } else { $ink }
    $restoreButton.FlatAppearance.BorderColor = if ($active -and $restoreButton.Enabled) { $blue } else { $rule }
    $refreshButton.Enabled = $true
}

function Start-Worker([string] $Action, [string] $CompletionMessage) {
    if ($script:worker) { return }
    $statusBadge.Text = '正在处理'
    $activity.Text = switch ($Action) {
        'Apply' { '正在启用全局设置。如出现管理员确认，请允许。' }
        'Restore' { '正在恢复保存的系统设置…' }
        default { '正在读取 Windows 当前设置…' }
    }
    $applyButton.Enabled = $restoreButton.Enabled = $refreshButton.Enabled = $false
    $spec = New-Object Diagnostics.ProcessStartInfo
    $spec.FileName = $powershell
    $spec.Arguments = "-NoProfile -ExecutionPolicy RemoteSigned -File `"$backend`" -Action $Action"
    if ($Action -eq 'Apply') { $spec.Arguments += ' -SystemWide' }
    if ($Action -eq 'Status') { $spec.Arguments += ' -Json' }
    $spec.CreateNoWindow = $true
    $spec.UseShellExecute = $false
    $spec.RedirectStandardOutput = $true
    $spec.RedirectStandardError = $true
    $spec.StandardOutputEncoding = [Text.Encoding]::UTF8
    try {
        $process = [Diagnostics.Process]::Start($spec)
        $script:worker = [pscustomobject]@{
            Process = $process
            Out = $process.StandardOutput.ReadToEndAsync()
            Error = $process.StandardError.ReadToEndAsync()
            Action = $Action
            CompletionMessage = $CompletionMessage
        }
    } catch {
        $statusBadge.Text = '无法启动'
        $activity.Text = '无法启动 Windows PowerShell。请刷新或重新打开工具。'
        $refreshButton.Enabled = $true
    }
}

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 175
$timer.Add_Tick({
    $worker = $script:worker
    if (!$worker -or !$worker.Process.HasExited) { return }
    $script:worker = $null
    $code = $worker.Process.ExitCode
    $stdout = $worker.Out.GetAwaiter().GetResult()
    $stderr = $worker.Error.GetAwaiter().GetResult()
    $worker.Process.Dispose()
    if ($worker.Action -ne 'Status') {
        $message = if ($code -ne 0) { '操作未完成。请检查管理员授权，或使用恢复原设置。' }
            elseif ($worker.Action -eq 'Apply') { '已启用。重新登录 Windows 后可看到显示语言变化。' }
            else { '恢复操作完成。重新登录 Windows 后可看到显示语言变化。' }
        Start-Worker 'Status' $message
        return
    }
    try {
        if ($code -ne 0) { throw $stderr }
        Show-Settings ($stdout | ConvertFrom-Json)
        $activity.Text = $worker.CompletionMessage
    } catch {
        $statusBadge.Text = '无法读取'
        $activity.Text = '未能读取 Windows 设置。请确认运行于 Windows 11，再刷新状态。'
        $refreshButton.Enabled = $true
    }
})

$applyButton.Add_Click({ Start-Worker 'Apply' })
$restoreButton.Add_Click({ Start-Worker 'Restore' })
$refreshButton.Add_Click({ Start-Worker 'Status' })
$form.Add_Shown({ if (!$SelfTest) { $timer.Start(); Start-Worker 'Status' } })
$form.Add_FormClosing({ if ($script:worker -and $script:worker.Action -ne 'Status') { $_.Cancel = $true } })
$form.Add_FormClosed({ $timer.Dispose(); $details.Dispose() })

if ($SelfTest) {
    $sample = [pscustomobject]@{
        TimeZone = 'Pacific Standard Time'; Culture = 'en-US'; MachineLanguage = 'en-US'
        UserDisplayLanguage = 'en-US'; RecoverySaved = $true
        WindowsDns = @(@{Name = '以太网'; Effective = @('1.1.1.1','1.0.0.1')})
        WindowsDoh = @(@{AutoUpgrade = $true}, @{AutoUpgrade = $true})
    }
    Show-Settings $sample
    if ($statusBadge.Text -ne '全局设置已启用' -or $applyButton.Enabled -or !$restoreButton.Enabled) {
        throw 'Enabled state test failed.'
    }
    if ($PreviewPath) {
        $activity.Text = '已启用。重新登录 Windows 后可看到显示语言变化。'
        $form.Show()
        [Windows.Forms.Application]::DoEvents()
        $bitmap = New-Object Drawing.Bitmap($form.Width, $form.Height)
        try {
            $form.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
            $bitmap.Save($PreviewPath, [Drawing.Imaging.ImageFormat]::Png)
        } finally { $bitmap.Dispose(); $form.Hide() }
    }
    $sample.WindowsDns[0].Effective = @('192.0.2.53')
    Show-Settings $sample
    if ($statusBadge.Text -ne '设置有差异，可恢复' -or !$applyButton.Enabled -or !$restoreButton.Enabled) {
        throw 'DNS drift test failed.'
    }
    $sample.RecoverySaved = $false
    Show-Settings $sample
    if ($restoreButton.Enabled -or !$refreshButton.Enabled) { throw 'No snapshot state test failed.' }
    $form.Dispose()
    'GUI self-test passed.'
    return
}

[void] $form.ShowDialog()
