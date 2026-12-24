# 旧版应用下载助手

把「找链接 → 打开旧版 iTunes → 搜索/粘贴链接 → 选版本 → 点下载」整合成一个窗口：
**粘贴 App Store 链接（或 App ID / 应用名称）→ 选版本 → 下载 IPA**。

不需要 iTunes，不需要原版「iOS旧版应用下载」工具，也不需要手动去网页复制链接。

## 目录

| 文件 | 说明 |
| --- | --- |
| `启动.cmd` | 双击启动（无控制台窗口） |
| `启动.lnk` | 快捷方式启动（推荐）：直接调 powershell 跑脚本，不经过 cmd，不会弹「打开文件 - 安全警告」 |
| `OldAppDownloader.ps1` | 主程序（PowerShell WinForms 界面） |
| `ipatool.exe` | 下载内核，基于开源项目 [majd/ipatool](https://github.com/majd/ipatool) v2.8.3 定制（Windows amd64，加了 `list-version-names` 命令），补丁源码在 `ipatool-patch\` |
| `IpaPlistTool.cs` | 二进制 plist 修改辅助（伪装旧版用，`Add-Type` 现场编译） |
| `.state\` | 登录态与本地加密密钥（自动生成） |
| `下载\` | 下载好的 `.ipa` 都放这里 |

## 使用

1. 双击 `启动.cmd`。
2. 选好右上「商店区域」（默认中国大陆），再粘贴任意一种：
   - App Store 网页链接：`https://apps.apple.com/cn/app/xxx/id6451407032`
   - 纯 App ID：`6451407032`
   - 应用名称：`红果短剧`
3. 点「查询版本」。第一次会弹出登录窗口：
   - Apple ID / 密码 / 2FA 验证码（可选，没填会再弹一次输入框）。
   - 密码只用于这一次登录，不保存；登录态保存在 `.state\`。
   - 本地密钥用 Windows DPAPI 加密保存在 `.state\passphrase.bin`，之后无需再输入。
   - **首次登录会按需读取 Apple 的 macOS 恢复镜像**：ipatool 用 HTTP Range 只取需要的片段（实测读取约 450 MB，不是整包 13 GB），提取出的组件缓存在 `.state\localappdata\`（约 95 MB），之后登录不再读取；状态栏会显示进度。
4. 列表里选版本（双击或点「下载所选版本」），IPA 下到 `下载\`。
5. 装到手机：用 爱思助手 / 同步助手 / iMazing / AppManager 等把 IPA 拖进设备即可。

## 区域（国区 / 外区）

- 右上角「商店区域」有 12 个区可选（中国大陆、美国、香港、台湾、日本、韩国、新加坡、英国、德国、法国、加拿大、澳大利亚），默认中国大陆。
- 这个下拉框影响：**按名称搜索**（iTunes Search API 的 `country`）、**应用信息**、**版本号/日期/更新说明** 的抓取（iTunes Store 页面接口的 `X-Apple-Store-Front`）。
- **列版本和下载** 走的是登录 Apple ID 所属的商店：ipatool 从账号的 StoreFront 取区域，没有单独的区域参数。
  - 用国区 Apple ID 登录 → 只能列/下国区商店上架的 App；
  - 要下外区 App，得登录对应区域的 Apple ID（并且该 App 在该区上架、账号已获取过；免费应用会自动获取）。
- 如果搜索区域和账号区域不一致，可能出现「能列出版本但下载失败」或版本号对不上，把区域切回账号所在区即可。

## 登录信息在哪 / 发给别人前怎么清

登录信息全部在 `.state\` 里：

| 文件 | 内容 |
| --- | --- |
| `.state\.ipatool\account` | 加密保存的账号（邮箱、密码、密码 token、区域） |
| `.state\.ipatool\cookies` | 登录 cookies |
| `.state\.ipatool\anisette-v4`、`kbsync-v1` | 登录用机器校验状态 |
| `.state\passphrase.bin` | 解密 account 用的本地密钥（Windows DPAPI 加密，只对当前用户有效） |
| `.state\localappdata\ipatool\` | Apple 组件缓存（约 95 MB）和 unicorn，不含账号 |
| `.state\versions-*.json` | 版本号缓存，不含账号 |

**发给别人前**：关掉程序，删掉整个 `.state\` 文件夹即可，对方打开后用自己的 Apple ID 登录（首次会重新加载约 95 MB 组件）。
不想让对方重新加载组件：只保留 `.state\localappdata\`，删掉 `.state\.ipatool\`、`passphrase.bin`、`versions-*.json`。
也可以直接用界面右上角「清除登录信息」按钮（先 revoke 再删这些文件）。

注意：`下载\` 里的 IPA 不受影响；IPA 里的 `iTunesMetadata.plist` 可能含你的 Apple ID 邮箱，发 IPA 时用「已下载 IPA 处理…」→「清除账号信息」。


## 已下载 IPA：去更新提示 / 伪装旧版 / 清除账号信息

主界面点「已下载 IPA 处理…」，窗口列出 `下载\` 里的 IPA；也可以用「选择 IPA 文件…」把别的目录的 IPA 加进来（比如原版工具或 iTunes 的产物）。选中后：

- **去更新提示** → 生成 `<原名>_去更新.ipa`：删除包里的 `iTunesMetadata.plist`，其余条目逐字节保留。装到手机后 App Store 不再把它当作已购应用跟踪，也就不提示更新。
- **伪装旧版** → 生成 `<原名>_伪旧版.ipa`：把 `iTunesMetadata.plist` 里的 `softwareVersionExternalIdentifier` 改成 `softwareVersionExternalIdentifiers` 数组的第一个（最旧）版本 ID，其它字段不动。App Store 会认为装的是最老版本，从而重新显示可更新。
- **清除账号信息** → 生成 `<原名>_清账号.ipa`：删掉 `iTunesMetadata.plist` 里的 `appleId` / `apple-id` / `userName`，以及 `com.apple.iTunesStore.downloadInfo.accountInfo`（里面有 AppleID、DSID、姓名），其它字段保留。发 IPA 给别人前用这个。

这两个做法是对照原版工具生成的 `_去更新.ipa` / `_伪旧版.ipa` 逐条比对出来的（去更新 = 只删 `iTunesMetadata.plist`；伪旧版 = 只改 `softwareVersionExternalIdentifier`，数组不变）。支持 XML 和二进制两种 plist（ipatool 下载的是二进制）。改写是整包重新打包，400 MB 的包约 8~10 秒。

## 打开时出现安全警告？

- 双击 `启动.cmd` 弹「打开文件 - 安全警告」是 Windows 对**带网络标记（MOTW）的 .cmd** 的提示：文件从下载的压缩包里解出来时会带上 `Zone.Identifier`。处理：用 `启动.lnk` 启动（不经过 cmd，不会有这个提示）；或右键 `启动.cmd` → 属性 → 勾选「解除锁定」→ 确定；或在本目录执行：
  ```powershell
  Get-ChildItem -Recurse | Unblock-File
  ```
- 如果弹的是 SmartScreen「Windows 已保护你的电脑」：点「更多信息」→「仍要运行」；未签名的程序无法完全关掉这个提示，除非给 exe 签名。

## 说明

- **IPA 安装兼容性**：ipatool 直接下载的 IPA 是 Go 重新打的 ZIP（大量条目带 data descriptor），我们用 .NET 重新打包时又丢了 Unix 权限位，iOS/爱思安装会失败。现在下载完成后会自动 `Repair-IpaZip` 重新打包：保留每个条目的 Unix 权限位（目录 0755、文件 0644、可执行 0755），所有条目尺寸写在本地头里（无 data descriptor），与 iTunes/旧工具产出的结构一致；去更新/伪装旧版/清账号三个功能也会保留权限位。

- **单实例**：重复双击 `启动.cmd` 不会再开第二个窗口，只会把已运行的窗口调到前台（命名互斥量 `Local\OldAppDownloader_SingleInstance`）。
- **版本号**：`ipatool.exe` 是定制构建（v2.8.3 + 新增 `list-version-names` 命令，补丁源码在 `ipatool-patch\`）。它逐个版本读取 App Store 下载元数据里的 `bundleShortVersionString`，所以**全部历史版本都能显示版本号**（红果短剧 77 个）。请求并发 8 路（可用环境变量 `IPATOOL_VERSION_NAME_WORKERS` 调 1–32）：红果 77 个约 20 秒，QQ音乐 346 个约 50 秒。结果缓存 12 小时在 `.state\versions-<AppID>.json`。注意：部分很老的版本 Apple 返回的元数据是当前版本号（比如 QQ音乐 有几十条显示 21.0.7），这类版本号不可靠。
- **日期/更新说明**：来自 App Store 页面接口，只有最近 25 条；更老的版本日期/说明为空。下载元数据里的 `releaseDate` 是过期值，不使用。
- 如果 `list-version-names` 失败，会退回用页面历史对齐最近 25 条，其余显示 External ID。
- **免费应用**：如果该 App 还没在你账号名下，会自动先「获取」一次授权（等价于在 App Store 点获取），再列版本。
- **付费应用**：不会自动购买。需要你已经在 App Store 买过（有授权），否则会提示先购买。
- **代理**：界面右下「使用系统代理」默认勾选，会把 Windows 当前系统代理传给 ipatool；
  如果代理软件没开，取消勾选即可直连。
- **2FA**：登录提示需要验证码时会自动弹框输入；验证码输错会显示失败原因，重新点「登录 Apple ID」再试。
- **想换 Apple ID**：点「登录 Apple ID」（已登录时会先确认，然后清除旧登录信息并弹出登录框，若 `.state\switch-email.txt` 存在会预填里面的邮箱/手机号）；关闭程序后删除 `.state\` 目录也可以，重开后会重新要求登录。
- **回退旧流程**：「在 iTunes 中打开」按钮会把当前 App 直接以 `itms://` 链接丢给 iTunes 12.6.5.3，
  省掉手动去网页复制链接再粘进 iTunes 的步骤；原版「iOS旧版应用下载 v5.4」仍可继续配合 iTunes 使用。
- 下载的 IPA 是 App Store 原包（FairPlay 加密），用 爱思助手 / 同步助手 / iMazing 可以直接装到任意设备，不要求设备登录同一个 Apple ID，也不要求设备已购买。
  但**首次打开**时 iOS 会校验购买凭证，弹出要求输入「下载该 IPA 时用的 Apple ID」的密码；输入一次后即可正常运行。
  所以分享给别人时，要把那个 Apple ID 的账号告诉对方（对方能登录一次即可）；若对方没有该账号，会卡在这个登录提示上。
- 因为是加密包、没有脱壳，不能重签名后用个人证书侧载（AltStore / Sideloadly 这类需要解密后的 IPA）。

## 常见问题

| 现象 | 处理 |
| --- | --- |
| 登录失败 `failed to get account ... keyring` | 点「登录 Apple ID」重新登录一次 |
| 登录报 `create macOS image workspace ... Access is denied` | 已修复：程序把 ipatool 的 `TEMP` / `LOCALAPPDATA` 指到 `.state\tmp`、`.state\localappdata`，更新脚本后重开即可 |
| 首次登录卡很久 / 流量大 | ipatool 2.8.x 首次登录会从 Apple 恢复镜像按需读取组件（Range 请求，不是整包 13 GB；实测约 450 MB 读取），缓存约 95 MB 在 `.state\localappdata\`，之后不再重复。网络慢时状态栏有进度 |
| `2FA code is required` | 弹框输入 6 位验证码（或重新登录时直接填在第三栏） |
| `license required` | 免费应用会自动获取；付费应用请先在 App Store 购买 |
| 查询很慢/超时 | 检查代理勾选状态，或换网络；ipatool 首次登录可能要好几分钟 |
| 版本号全是「（未知）」 | 定制版 ipatool 的 `list-version-names` 没跑成功（看日志里的「获取版本号失败」）。删除 `.state\versions-<AppID>.json` 后可重试；也可直接用 External ID 选择 |
| 下载中断 | 重新选同一版本再点下载（已存在的文件会自动加序号，不覆盖） |
