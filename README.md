# Claude Windows 环境切换

一个用于 Windows 11 的中文桌面工具。使用 Claude 前，可以切换 Windows 时区、显示语言和系统 DNS，结束后用同一个界面恢复原设置。

## 开始使用

需要 Windows 11、Windows PowerShell 5.1、管理员权限，以及已安装的英语（美国）显示语言包。可在 Windows 的「设置 → 时间和语言 → 语言和区域」中查看语言包。

1. 从 [GitHub Releases](https://github.com/oldcatnine/claude-windows-environment/releases/latest) 下载 `Claude-Windows-Environment.exe`。
2. 双击 EXE 查看当前设置。使用源码时，解压项目后双击 `启动图形界面.cmd`。
3. 点击「启用全局设置」。Windows 提示提权时，使用同一个账户确认。
4. 如需让 Windows 菜单切换语言，保存工作后注销并重新登录。
5. 测试结束后点击「恢复原设置」。如需切回原显示语言，再注销并重新登录。

## 修改范围

| 项目 | 启用后 |
| --- | --- |
| Windows 时区 | 美国太平洋时区，自动处理当地夏令时 |
| Windows 区域格式 | 当前用户使用英语（美国）的日期、数字和货币格式 |
| Windows 显示语言 | 系统首选语言和当前用户显示语言设置为英语（美国） |
| Windows DNS | 将物理网卡的 IPv4 DNS 改为 `1.1.1.1` 和 `1.0.0.1`，启用 Windows 的 Cloudflare DNS-over-HTTPS 自动升级，并允许在加密查询失败时回退 |

Windows、浏览器和代理软件可以有各自的解析路径。启用 Clash 等软件的 TUN 模式时，虚拟网卡可能继续使用其自己的解析器。部分应用也会使用自己保存的界面语言。

本工具用于配置和验证 Windows 环境。公网出口由实际网络决定，Claude 的服务可用性以 Anthropic 公布的条件为准。本项目与 Anthropic、Cloudflare 和 CleanIP 无隶属关系。

## 恢复设置

程序在首次切换前把原设置保存到 `%LOCALAPPDATA%\CleanIPEnvironmentSwitch\original.json`。重复启用时保留同一份恢复记录。恢复成功后清除记录；如果复原报错，保留该文件，检查网络适配器是否仍可用后再重试。恢复文件只需保留在本机。

如果图形界面无法启动，也可以在解压目录打开 Windows PowerShell：

```powershell
.\EnvironmentSwitch.ps1 -Action Status
.\EnvironmentSwitch.ps1 -Action Apply -SystemWide
.\EnvironmentSwitch.ps1 -Action Restore
```

## 从源码打包

在项目目录用 Windows PowerShell 5.1 执行 `./Build-PortableExe.ps1`，单文件生成在 `dist`。EXE 内含图形界面和设置脚本，运行时使用 Windows 自带的 PowerShell，不需要旁边放脚本文件。

## 许可证

[MIT](LICENSE)
