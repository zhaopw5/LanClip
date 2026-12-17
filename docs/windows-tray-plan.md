# LanClip Windows托盘故障修改计划

适用基线为main的e964179，Windows 0.1.2。先执行第1阶段，再决定是否调整部署。本文纠正HANDOFF.md第3节和第6节的权限解释。保留旧记录中的原始数值，撤回“Explorer以管理员身份运行、必须提权”的结论。

## 已有证据与待验证结论

| 对象 | 证据 | 可得结论 |
| --- | --- | --- |
| Desktop | icacls未显示完整性标签 | 没看到显式Low |
| myApps | Low，含OI、CI，无I | 本层显式设置，向文件和子目录传播 |
| lanclip、dist、发布目录、LanClip.exe | Low，含I | 继承了Low |
| standUp目录及其exe | 目录Medium无I，exe为Medium含I | 该分支有显式Medium设置 |
| 旧进程记录 | LanClip 4096，任务栏及standUp 8192 | Low对Medium，需按新PID复测 |

尚未确定谁设置了标签。CodexSandboxUsers访问项不能证明操作者。旧原生探针失败与实际LanClip注册失败也要分开记录。原有C#比较大小的逻辑可以检测相对差异，错误在于把差异解释成管理员权限，并把对象创建当成注册成功。

## 1. 先做最小对照，先交一张结果表

1. 运行 `git status --short --branch` 和 `git rev-parse HEAD`。核对用户正在使用的实例路径、启动时间、PID、端口和数据目录。保留未提交修改。不得用旧PID结束进程。
2. 在用户普通交互式PowerShell中运行 `./scripts/inspect-tray-integrity.ps1`。如果Agent终端受限，记录限制，并区分用户终端与Agent终端。记录任务栏实际所有者和测试进程RID。不要从父进程或文件路径推定子进程级别。
3. 使用同一可信源码、同一SDK和发布参数，在干净工作区只构建一次。普通用户在允许的位置准备两个全新测试目录，A位于原Low树下，B位于用户的LocalAppData普通目录。将同一批可信构建产物分别复制进去，不带data，不复制安全描述符，不从可被低权限改写的目录直接提升运行。核对发布文件相对路径和SHA256一致，分别用icacls实测exe标签。若环境不允许写某目录，报告限制，不绕过沙箱。
4. 用同一个普通用户终端依次正常启动A和B，不用runas。使用独立于生产的空白测试数据目录和空闲端口，例如 `--data-dir "<测试目录>" --port 18765`。两次使用相同的初始设置。每轮只退出本轮测试实例，确认端口释放。不要配对真实手机或复制敏感内容。单实例锁按数据目录区分，必须确认出现了预期路径的新PID。
5. 每次启动后重新运行诊断脚本。脚本中“Published exe”固定指向仓库dist，B以运行中进程路径和单独执行的icacls为准。检查任务栏及隐藏图标区，点开菜单、恢复窗口、退出。无法观察桌面时请用户只确认这些视觉结果。不要把没有弹窗记作成功。

| 轮次 | 版本和哈希 | exe标签 | 启动者、应用、任务栏RID | 新PID | 图标及菜单 | 隐藏后恢复 | 结论 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| A | 待测 | | | | | | |
| B | 待测 | | | | | | |

- A为Low且失败，B为Medium且成功时，复测一次。可将普通目录部署作为已验证的解决方案。路径也有变化，不能断言标签是唯一原因。
- B进程仍为Low时，检查启动者令牌、实际映像路径、继承标签、是否命中旧实例。此时暂缓迁移。
- B与任务栏均为Medium仍失败时，用同一最小探针在两处对照。核查NIM_ADD返回值、句柄及图标ID、消息循环、图标资源、Explorer重建和溢出区。探针成功而应用失败时再查WinForms生命周期。不要仅凭GetLastError为0判成功。
- 两边都成功或结果不稳定时，记录时序、重复启动和实际实例，保留未复现状态。不得填写推测结果。

## 2. 修正诊断及界面

- windows/Core/TraySupport.cs返回双方原始RID和查询状态。按区间解码，保留未知值，读取失败不能等同于同级。单测覆盖4096、8192、8448、12288、查询失败和双方相等。
- windows/UI/MainForm.cs将“已创建NotifyIcon”“系统已确认注册”“用户可见和可交互”分别记录。仅有对象非空、Visible或权限比较结果时，不记录注册成功。无法确认时保留可恢复的任务栏入口。检查启动、点X、--minimized、重复启动、Explorer重建及退出路径。
- 联查windows/Program.cs、windows/UI/SettingsDialog.cs、ChoiceDialog、AppPaths和locale/zh.json、en.json。移除因相对级别差异而诱导管理员重启的入口及误导文案。先检查引用，保留其他对话框和兼容参数。不要给联网剪贴板服务默认管理员权限。

## 3. 对照成功后再调整发布

- scripts/build-windows.ps1和deploy.ps1区分构建产物与用户安装。先发布到新暂存目录并验证，再替换，避免当前脚本先删旧文件后构建失败。保留便携模式、SkipWindowsBuild及Android发布行为。不要自动修改myApps的权限。
- 建议用户安装路径为 `%LOCALAPPDATA%\Programs\LanClip`，数据为 `%LOCALAPPDATA%\LanClip\data`。AppPaths默认优先使用exe旁的data，需让普通双击、快捷方式和已有自启动入口选择一致的数据路径。保留显式--data-dir优先级，避免出现两个实例或空历史。
- 先用模拟数据测试迁移、重复迁移、目标非空、文件占用、磁盘写入失败和回滚。正式切换前确认用户已正常退出，备份原data并校验，再复制完整目录。核对历史、图片、设备、设置和序号，以当时实测为准。目标已有数据时停止覆盖。失败时保持旧程序、旧数据和入口可用。未经授权不要改启动项、结束生产进程或迁移真实数据。

## 4. 验收与交接

每阶段单独提交。运行Windows Release构建和适用的隔离测试，先检查tests/e2e_smoke.py及tests/qa_reverify_fixes.py是否会操作真实配置。验证普通启动无UAC、托盘菜单、关闭后恢复、重复启动、无托盘时可恢复、退出释放端口、升级保留数据。Explorer重建先模拟消息，真实重启需用户同意。

更新README、HANDOFF开头勘误、CHANGELOG及测试记录。报告提交号、实际程序和数据路径、A/B表、未测项和回滚方法。没有实机结果就写“待验证”。不上传用户日志、SID、配对凭据或剪贴板内容。

## 微软资料

[完整性RID表](https://learn.microsoft.com/en-us/windows/security/threat-protection/auditing/event-4688) · [强制完整性控制](https://learn.microsoft.com/en-us/windows/win32/secauthz/mandatory-integrity-control) · [icacls继承标志](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/icacls) · [Shell_NotifyIconW返回值](https://learn.microsoft.com/en-us/windows/win32/api/shellapi/nf-shellapi-shell_notifyiconw)
