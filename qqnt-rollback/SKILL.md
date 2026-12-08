---
name: qqnt-rollback
description: 在 Windows 上把被自动更新（热更新）升级了的新版 QQ（QQNT，9.9.x）回滚到用户原来用的旧版本，并拦住热更新不让它再升回去：从安装目录和 updater.log 查清用户原来到底是哪个版本，找回已被官方下架的旧版安装包（winget-pkgs 提交历史拿官方地址和 SHA256，互联网档案馆下载），核对哈希和腾讯签名，备份聊天数据库，提权移走旧安装目录、装到指定路径，最后用 versions 目录的 ACL 拦截热更新。凡是用户说 QQ 自动更新了、不喜欢新版 QQ 界面、想退回旧版 QQ、想关掉 QQ 自动更新、找旧版 QQ 安装包、QQ 设置里的"经典模式"不是原来的样子，都应使用本技能——即使用户只说了"QQ 又变样了"。
---

# QQNT 回滚旧版并拦截热更新（Windows）

## 先说结论

- **先弄清用户原来是哪个版本**，别看到 `versions` 目录里有个旧 zip 就当成旧版。那个 zip 可能是下载好却一直没装上的更新包。以 `versions\config.json` 的 `prevVersion` 和 `%APPDATA%\QQ\log\updater.log` 为准。
- **热更新通常原地覆盖**，旧版文件一般已经没了，要重新找安装包。
- **设置里的"界面模式 → 经典模式"不是真正的旧界面**，用户试过不满意，不要再推荐。
- **旧版安装包**：官方 CDN 下架后返回 404。到 winget-pkgs 的提交历史里查清单，拿到官方地址和 SHA256，再从互联网档案馆（Wayback Machine）下载。下完必须核对 SHA256 和腾讯签名。
- **装之前备份 `nt_qq\nt_db`**，移走旧安装目录（不删），由用户在安装程序里自己选路径。
- **拦截热更新**：给 `versions` 目录加 `Everyone:(DENY)(WD,AD)`，只禁止新建文件和文件夹。脚本是 [scripts/qqnt-hotupdate.ps1](scripts/qqnt-hotupdate.ps1)，支持 `-Check`/`-Block`/`-Unblock`。

## 1. 摸清现状（只读）

1. 找安装目录：`HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\QQ` 的 `UninstallString`/`DisplayIcon`，或 `HKLM\SOFTWARE\WOW6432Node\Tencent\QQNT` 的 `Install`。也可以看正在运行的 `QQ.exe` 路径。用户常把它装在非默认位置，比如 `D:\Program Files\社交软件\QQ`。
2. 目录结构（9.9.x）：
   - 根目录的 `QQ.exe` 只是启动器，`QQ.exe` 和卸载项的版本号都停在**安装包版本**，热更新不会改它们。
   - 真正的程序在 `versions\<版本>-<构建号>\`，比如 `9.9.37-54395`。
   - `versions\config.json` 记录各个版本：`baseVersion` 是安装包版本，`curVersion` 是当前用的，`prevVersion` 是上一个，`readyVersion` 是已下载、等下次启动安装的。
   - `versions\channel.json` 里的 `Hotupdate` 表示更新走后台热更新。
   - 根目录 `resources\app\versions\9.9.15-xxxxx` 是 2024 年老目录结构留下的，不是用户最近用的版本。
3. 用 `scripts/qqnt-hotupdate.ps1 -Check` 一次看完上面这些和日志。
4. **日志 `%APPDATA%\QQ\log\updater.log` 是 UTF-8 编码**，PowerShell 5.1 读要加 `-Encoding UTF8`，否则中文乱码。里面每次启动都会打印 config.json 的内容，`onPrepareUpdateComplete` 和 `startAutoUpdate curVersion:` 能看出哪天从哪个版本升到了哪个版本。
5. 实际案例（2026-11）：
   - `versions` 里有 `9.9.35-52892.zip`（9 月下载，1.2GB，内容完整），看着像旧版；
   - 但用户记得"弹了很多次下次启动更新，都失败了"。查 config.json 和日志，用户 11-15 之前一直用 9.9.19-35469，9.9.35 是没装上的更新包；
   - 9.9.37 的目录里还有 2025 年的旧文件，说明这次更新是在 9.9.19 的目录上原地打补丁，9.9.19 的文件已经不在了。

## 2. 找回旧版安装包

1. 安装包文件名格式是 `QQ_<版本>_<发布日期yymmdd>_x64_01.exe`，比如 `QQ_9.9.19_250523_x64_01.exe`。winget 里的版本号写作 `9.9.19.35469`。
2. `winget show --id Tencent.QQ.NT --versions` 只列出还在仓库里的少数版本，旧版通常已被移除。去 git 历史里找：
   ```
   gh api "repos/microsoft/winget-pkgs/commits?path=manifests/t/Tencent/QQ/NT/<版本.构建号>&per_page=5" --jq '.[] | .sha + " " + .commit.message'
   gh api "repos/microsoft/winget-pkgs/contents/manifests/t/Tencent/QQ/NT/<版本.构建号>/Tencent.QQ.NT.installer.yaml?ref=<"New version" 那次提交的 sha>" --jq .content | base64 -d
   ```
   清单里有 x86、x64、arm64 三个地址和各自的 `InstallerSha256`。
3. 先试官方地址 `dldir1.qq.com` / `dldir1v6.qq.com`，下架的版本会返回 404。
4. 再查互联网档案馆：`https://archive.org/wayback/available?url=dldir1.qq.com/qqfile/qq/QQNT/Windows/<文件名>`，或者用 CDX 接口 `https://web.archive.org/cdx/search/cdx?url=<同上>&output=json` 看时间戳和大小。下载时在时间戳后加 `id_` 拿原始文件：`https://web.archive.org/web/<时间戳>id_/https://dldir1.qq.com/...`。一般存的是 `dldir1` 的地址，`dldir1v6` 的没存。
5. 下载约 176MB，用 `run_in_background`。下完必须核对：SHA256 与 winget 清单一致；`Get-AuthenticodeSignature` 为 `Valid`，签名方是 `CN=Tencent Technology (Shenzhen) Company Limited`。任何一项对不上都不能装。
6. 安装包放进用户的中转目录，单独建一个文件夹（如 `D:\中转站\QQ_9.9.19_旧版安装包\`）。**这个包已经很难再找到，用户要求保留，不要清理。**

## 3. 备份和安装

1. **聊天数据路径常被用户改过**，不一定在 `文档\Tencent Files`。在 `%APPDATA%\QQ\log`、`%APPDATA%\QQ\logs` 里搜 `Tencent Files`，就能看到真实路径，比如 `D:\Kandao\Documents\Tencent Files\<QQ号>\nt_qq`。
2. 确认 QQ 已完全退出，用 `robocopy <...>\nt_qq\nt_db <备份目录>\nt_db /E /R:1 /W:1` 备份（约 3～4GB，几秒完成）。robocopy 退出码 1 表示复制成功。
3. 安装目录在 `Program Files` 下时，移动需要管理员权限。写一个 `.ps1`（含中文，**必须带 UTF-8 BOM**），用 `Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File <脚本>"` 运行。脚本里做三件事：
   - 把旧目录移到同级的 `_待删除\QQ_<新版本号>`；
   - 建好新的上级目录；
   - `Start-Process <安装包> -Wait` 打开安装程序，并把结果写进日志文件，方便回头核对。
4. **安装程序让用户自己点**：UAC 选"是"，选自定义安装，路径填用户想要的位置（比如 `D:\Programs\社交软件\QQ`）。装完先别登录，等核对。
5. 安装程序会自动把这几处更新到新路径，不用手改：
   - 卸载项（`Uninstall\QQ`）；
   - `Tencent\QQNT\Install`；
   - `HKCR\tencent\shell\open\command`（指向 `versions\<版本>\resources\app\timwp.exe`）。

## 4. 拦截热更新

```
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\qqnt-hotupdate.ps1 -Block
```

- 原理：在 `versions` 目录本身加 `Everyone:(DENY)(WD,AD)`，不继承到子目录。
  - 能挡住的：热更新要往这个目录写 zip、解压出新版本目录，这两步都会失败。
  - 不受影响的：已有的 `config.json`、`setting.json` 仍可修改；当前版本子目录里的文件不受影响。
- 用户账号对 `versions` 有完全控制权时（新装后一般有），不需要提权。
- 实测：拦截后 QQ 完全退出再打开，能正常启动、收发消息。截至 2026-11-15，还没遇到真正的更新下载被挡下，以后可以用 `-Check` 看日志里有没有写入失败的记录。
- QQ 仍可能提示"下次启动更新"，装不上，忽略即可。
- 如果服务器推送的是**完整安装包**（日志里 `isFullUpdate: true` 或 `readyInstaller` 有值），会弹 UAC 要求运行安装程序。让用户点"否"。
- 以后想升级：先 `-Unblock`。

## 5. 核对

1. 用 `-Check` 确认以下几点：
   - `curVersion` 是旧版本号；
   - `versions` 里只有这一个版本目录；
   - 拦截已开启；
   - 注册表三处都指向新路径。
2. 让用户完全退出 QQ（托盘里也退出）再打开，确认能登录、收发消息、历史记录都在。
3. 已知风险，事先告诉用户：
   - **服务器可能要求最低版本**，旧版会提示"版本过低"、不让登录。9.9.19 在 2026-11-15 还能正常登录。
   - **被新版打开过的数据库，旧版可能读不了**，有人反映降级后收不到消息。9.9.37 退到 9.9.19 实测没问题。出问题时先从备份恢复 `nt_db`。

## 别踩的坑

- `reg query HKLM\SOFTWARE /s /f <路径>` 全表搜索要超过 5 分钟。直接查上面列出的那几个键。
- 不要对 `D:\` 做 `Get-ChildItem -Recurse` 找安装包，会被 `.pnpm-store` 之类的目录拖死。去下载目录和中转目录找，找不到就去 winget 历史和档案馆。
- 用户机器上不允许删文件：旧安装目录、备份、临时文件一律移到 `_待删除\`，或者原地保留，由用户自己删。
- 用户说"装在 X 目录"时，先看看 X 下面已有哪些软件。如果用户正在把软件从 `Program Files` 迁到自己的目录，就是要整个 QQ 换新路径，而不是另装一份。
