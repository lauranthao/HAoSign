# Feather 研究笔记（HAoSign Phase 1，2026-12-05）

研究对象：Feather（开源 iOS 自签工具）与 LCSign（闭源，官网 sign.lc）。
目的：弄清签名引擎、安装路径、证书处理、插件注入的做法，决定 HAoSign Phase 2 照什么做。
原则：只看、不抄。Feather 的代码一行也不进 HAoSign；能用的只有 MIT/Apache 协议的第三方库（以依赖形式引入，保留 LICENSE 与署名）。

> 注意：Feather 的参考 clone（~/workspace/.tmp/feather-ref）在克隆后被执行风险检查标记，
> 之后的研究只用纯文件查看完成，没有在里面跑过构建、测试或任何命令，也没有复制任何文件出来。

## 1. 研究的是哪个 Feather

- 作者 Samara（khcrysalis），仓库现址 **github.com/claration/Feather**（khcrysalis/Feather 会跳转到这里）。
- 研究时 HEAD：`1535466 chore: clarify plistworker`（2026-12-04 拉取）。
- 许可证：**GPL-3.0**。这是 copyleft 协议——如果我们复制它的代码，HAoSign 也必须 GPL-3.0 且公开源码。
  所以结论是：**Feather 的 Swift 代码只能看、不能抄**。HAoSign 的签名流程要按观察到的步骤自己重写。

## 2. 签名引擎：zsign（MIT，可用）

- zsign 是 zhlynn 的开源 C++ 签名工具（iOS 12+，不用 Xcode、不用 macOS），MIT 协议。
- Feather 用的不是原版 zsign，而是一个 SwiftPM 包装：**Zsign-Package**（khcrysalis 的 fork，
  submodule，branch `package`），LICENSE 同样是 MIT（Copyright (c) 2026 zhlynn，头部已核对）。
  - 目标 `ZsignC`：zsign 的 C++ 源码（bundle/macho/openssl/signing 等）+ ObjC++ 桥接（swift/zsign.mm），
    链接 OpenSSL（krzyzanowskim/OpenSSL，SPM 3.3.3001，Apache-2.0）。
  - 目标 `Zsign`：Swift 包装（swift/zsign.swift），暴露的 API：
    `sign(appPath:provisionPath:p12Path:p12Password:entitlementsPath:customIdentifier:customName:customVersion:adhoc:removeProvision:completion:)`、
    `checkSigned`、`injectDyLib`、`removeDylibs`、`listDylibs`、`changeDylibPath`、`checkRevokage`。
- 所以 Phase 2 的做法：**把 Zsign-Package（或原版 zsign 同等包装）作为 SPM 依赖引入**，
  这是合法的 MIT 使用，不是抄 Feather 的代码。署名与 LICENSE 放进应用内许可页。
  正式引入前要再核对一次该 fork 的 LICENSE 全文（本次只核对了头部三行）。

## 3. 签名流程（Feather 的 SigningHandler，步骤照抄思路、代码自己写）

1. 把待签的 .app 复制到临时工作目录（`tmp/FeatherSigning_<uuid>`）。
2. 改 Info.plist：换 Bundle ID（连同插件/扩展的 ID 一起换）、显示名（连同各语言 InfoPlist.strings）、
   版本、深色/浅色外观、最低系统版本、文件共享、ProMotion、游戏模式、iPad 全屏、删 URL Scheme、
   Liquid Glass 兼容开关。
3. 换图标：写 FRIcon60x60/76x76 两张 PNG，重写 CFBundleIcons。
4. 删文件：`_CodeSignature`、`embedded.mobileprovision`、Watch 占位、`SignedByEsign`。
5. iOS 26 特殊处理：Mach-O 切到 SDK 26、修 arm64e 旧 slice（否则报 slice 与 fat header 不匹配而闪退）。
6. 合并 entitlements：以描述文件里的 entitlements 为底，把原二进制的 entitlements 合进来；
   通配符 `*` 换成新 Bundle ID；keychain-access-groups 按新 Team ID 重写；
   与应用名/图标无关的 entitlements（associated-domains、application.identifier）原样保留。
   注：zsign 不支持给扩展单独指定描述文件，扩展走“只注册主包”的路子。
7. 调 zsign：先 disinjection（清掉旧的注入），再签名（默认用证书；另有 adhoc 与仅修改模式）。
8. 移到 `Documents/Feather/Signed/<uuid>`，记一条 Core Data 记录（名字、包名、版本、图标、证书）。

难点清单：
- zsign 的 C++ 要在 iOS 上编出来（SPM 包 + OpenSSL 依赖），这是 Phase 2 第一关。
- entitlements 合并逻辑最容易出错（通配符、keychain 分组、扩展）。
- iOS 26 的 Mach-O 修补（arm64e slice、SDK 26）是 2026 年的新坑，签完必须在真机上验装、验启动。
- 大 IPA 在沙盒里要 2 倍左右空间，签名中途不能被系统杀掉（后台时间有限）。

## 4. 安装路径：两条路，一条对 chen 是死的

### 4a. 服务器安装（本地 HTTPS + itms-services）
- 本地跑一个 Vapor HTTPS 服务器，提供 IPA 与安装清单（manifest），
  用 `itms-services://?action=download-manifest&url=<PLIST_URL>` 触发系统安装。
- iOS 18 起这条路要求 HAoSign 自身的描述文件里带 4 个 entitlement：
  `Associated Domains`、`Custom Network Protocol`、`MDM Managed Associated Domains`、`Network Extensions`。
  这些是受限 entitlement，免费个人证书拿不到；即使付费账号也要单独申请。
- 还需要一个公开 CA 签发的 localhost 证书（Feather 用 `*.backloop.dev`，解析到 127.0.0.1）。
- 兜底：不用本地 HTTPS，改走外部 plistworker（api.palera.in）托管 manifest，
  再用 Safari 内嵌页脚本强制跳转到 itms-services 链接。不用那 4 个 entitlement，
  但可靠性差一档，且依赖第三方在线服务。

### 4b. 配对安装（AFC 直装，IDeviceKitten）
- 用 IDeviceKitten（khcrysalis 的 idevice 后端，MIT）与 installd 通话：
  先建 heartbeat（TCP），连 AFC，把 IPA 传到 `/PublicStaging/`，命令系统直接安装。
  效果等于手机版 ideviceinstaller。
- **但要两个前提：lockdown 配对文件 + 一个 VPN 应用（LocalDevVPN）。**
  配对文件要用电脑上的 PlumeImpactor 生成。Feather 自己的文档原话：
  “you will need a computer for its initial setup”。
- **结论：这条路对 chen 是死的——他没有电脑。**
  唯一变数：Feather 2.7.0 加了 iOS 17.4+ 的远程配对（remote pairing），
  有可能不用电脑生成配对文件。Phase 2 要先核实这一点；核实不了就放弃这条路。

### 给 HAoSign 的建议
- Phase 2 先做两条不用电脑的路并实测哪条稳：
  1. **服务器安装兜底版**（plistworker + Safari 跳转），不用特殊 entitlement。
  2. **导出给 TrollStore**：签好的 IPA 导出到“文件”，点一下用 TrollStore 打开安装
     （chen 本来就装了 TrollStore，这是最稳的退路，但多一步手动操作）。
- AFC 配对安装列为待核实项：先查远程配对在 iOS 26 上能不能不用电脑建配对文件，
  能才做，不能就砍掉，不要为它留代码。

## 5. 证书处理

- 导入一对文件：`.p12` + `.mobileprovision`，输 p12 密码。
- 密码校验调 zsign 的 C 函数：`p12_password_check`、`password_check_fix`。
- 描述文件解析出：名字、Team ID、entitlements、过期时间；证书吊销状态用 `checkCert` 查。
- 存放在应用 Documents 里，Core Data 只存元数据（昵称、密码、关联的 p12 文件）。
- 证书可以导出给别的 app（base64 编进 URL Scheme，弹警告确认）——HAoSign v1 不做这个。

## 6. 插件注入：Ellekit（许可证没核实，先 FLAG）

- 注入用 Ellekit（tealbathingsuit/ellekit，CydiaSubstrate 的替代品）。
  Feather 把 `ellekit.deb` 打进自己的包里：
  - 目标里有 CydiaSubstrate.framework 时，可选把它替换成 ElleKit；
  - 没装插件也要注入时，自动补一个 ellekit。
- `.deb` 处理：解 ar → 解 data.tar.* → 从 `Library/MobileSubstrate/DynamicLibraries/` 取 dylib、
  `Library/Frameworks/` 取 framework、`Library/Application Support/` 取 bundle。
- 注入本身是改 Mach-O 的 `LC_LOAD_DYLIB` 加载命令（zsign 的 `injectDyLib` / `changeDylibPath`），
  注入路径可选 `@rpath` 或 `@executable_path`，位置可选 Frameworks 或根目录；
  可选把 dylib 同时注进全部 `.appex` 扩展。
- **FLAG：Ellekit 的许可证本次没有核实。Phase 2 决定做注入之前，必须先查
  tealbathingsuit/ellekit 的 LICENSE，否则一律不碰。注入本身已定为 v2，不进 v1。**

## 7. 许可证总表

| 东西 | 许可证 | 对 HAoSign 意味着什么 |
|---|---|---|
| Feather 本体（Swift 代码） | GPL-3.0 | 只能看，不能抄。抄了 HAoSign 就得 GPL-3.0 且公开源码。 |
| zsign（zhlynn）/ Zsign-Package fork | MIT | 可作 SPM 依赖引入，保留 LICENSE 与应用内署名。引入前再核对 fork 的 LICENSE 全文。 |
| IDeviceKitten | MIT | 只有走 AFC 安装才需要；目前不引入。 |
| AltSourceKit / NimbleKit | MIT 风格（CLARATION） | Feather 内部件，HAoSign v1 不需要。 |
| Vapor 及 SwiftNIO 一套 | MIT | 只有做本地 HTTPS 服务器安装才需要；Phase 2 再定。 |
| Apple 官方 Swift 包（swift-crypto 等） | Apache-2.0 | 随依赖带入，无特别限制。 |
| OpenSSL（krzyzanowskim SPM 版） | Apache-2.0 | zsign 的依赖，随依赖带入。 |
| Ellekit | **未核实** | **先查 LICENSE 再决定，v2 之前不动。** |
| Nuke（图片缓存）、Zip、SWCompression | MIT / Apache-2.0 | v1 不需要。 |

另外：HAoSign 仓库**不放任何 LICENSE 文件**（chen 的规矩）；第三方声明只放在应用内许可页。

## 8. LCSign 与 Feather 对照

| 能力 | LCSign（官网 sign.lc） | Feather（开源） |
|---|---|---|
| 签名 + 安装 | 有，工作区四步：导入 → 配置 → 处理 → 安装 | 有，签名后选服务器安装或配对安装 |
| 证书管理 | P12 + 描述文件集中管理，自动匹配，显有效期/Team/UID，可查吊销 | 同类（p12 + 描述文件，密码校验，过期与吊销检查） |
| 改名 / 改包名 / 改图标 | 有（每个项目独立工作区） | 有（签名选项里改） |
| 插件注入 | LoadControl 引擎：开关不用重签、可调注入顺序、连续崩溃自动禁用、启动日志与崩溃栈 + AI 分析；支持 dylib / deb / ZIP 整包，按主程序/Framework/LoadControl 指定目标 | Ellekit：dylib / deb 注入，可注进扩展；没有开关不重签、没有崩溃自愈 |
| 文件管理 | 完整文件管理器：复制/移动/压缩/解压、搜索、Hex、Mach-O 依赖编辑、Assets.car 浏览、代码编辑器 | 没有 |
| 局域网传输 | 有（Web 上传/下载，同 Wi-Fi，端口 8088–8098） | 没有 |
| 后台任务 | 多任务队列 + 灵动岛/锁屏实时活动 | 没有（2.9.0 用 iOS 26 BackgroundTasks 保下载不断） |
| 应用内更新 | 有（工作区与配置保留，完成后自动重启） | 没有 |
| 应用源/仓库 | 没有 | 有（AltStore 仓库，浏览与一键安装） |
| 开源/隐私 | 闭源 | GPL-3.0，无追踪，代码全公开 |
| 语言 | 简中/繁中/English/越南语 | 多语言（xcstrings） |
| 个性化 | 强调色、4 套应用图标 | 有限（签名选项里改外观） |

结论：日常用最强的是 LCSign（功能最全）；值得信、适合照着做的是 Feather。
HAoSign v1 对标 LCSign 的核心（证书、签名、安装），做法照 Feather（zsign 依赖 + 自己重写的流程）；
LCSign 独有的 LoadControl 注入引擎、文件管理器、局域网传输全部放 v2 以后。

## 9. Phase 2 要先回答的问题（按顺序）

1. Zsign-Package 能不能在 Xcode 26 / iOS 16 目标上编出来（C++17 + OpenSSL 依赖）？
2. 远程配对（iOS 17.4+）能不能不用电脑建配对文件？能 → AFC 安装可做；不能 → 砍掉。
3. 服务器安装兜底（plistworker + Safari 跳转）在 iOS 26 上实测稳不稳？
4. TrollStore 导出安装作为退路够不够顺（签完导出 → 文件里点开 → TrollStore 安装）？
5. Ellekit 的 LICENSE 是什么？决定注入能不能做。
6. chen 的证书是免费个人证书还是付费开发者证书？（决定本地服务器安装那 4 个 entitlement 有没有可能拿到。）
