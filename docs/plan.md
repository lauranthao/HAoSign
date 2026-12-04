# HAoSign 计划

HAoSign：手机上给 IPA 签名的工具。不用电脑：导入自己的开发者证书，导入 IPA，签好直接装到手机上。

方向：功能对标 LCSign（证书、签名、安装），做法照开源 Feather（zsign 依赖 + 自己重写的流程）。
研究细节见 `docs/research/feather-study.md`。

## v1：能签名、能装（Phase 2 做）

### 证书
- 导入 `.p12` + `.mobileprovision` 一对文件，输 p12 密码，校验密码对不对。
- 证书列表：名字、Team ID、过期时间；设一个默认证书；删除证书。
- 证书只存在手机本地，不上传任何地方。

### 应用
- 从“文件”导入 IPA，也支持分享菜单“用 HAoSign 打开”。
- 应用列表：名字、版本、包名、图标；删除。
- 每个应用就是一个工作区：改名、改包名在签名时一起做。

### 签名
- 选证书签一个 IPA：可改包名、可改显示名。
- 签名过程显示进度，签完告诉你成没成、失败原因写明白。
- 签名用 zsign（MIT 协议的开源签名库，以依赖形式引入，代码自己写）。

### 安装 / 导出
- 签完直接装到手机上（不用电脑的安装路子，Phase 2 实测定哪条最稳）。
- 退路：签好的 IPA 导出到“文件”，用 TrollStore 打开安装。

### 设置
- 关于：版本号。
- 开源许可与致谢：第三方声明只放在这里，不写进 README。

## v2：以后再做，不进 v1

- 插件注入（dylib / deb，Ellekit；许可证没核实之前不动）。
- 换图标。
- 多证书切换（v1 只认一个默认证书；v2 签名时可以每个应用挑证书）。
- 文件管理器（浏览、解压、Hex、Mach-O 编辑）。
- 后台队列 + 灵动岛进度。
- 局域网传输。
- 应用源/仓库浏览。
- 应用内检查更新。

## 版本

- 当前：0.1.0 build 1（架子版本，只有证书、应用、设置三个空页面，签名功能还没接）。
- 发版规矩和其他应用一样：只加 build 号，不升版本号；每次发版代码先推上 GitHub，
  包内版本和 GitHub 发行版一致，发行页上挂 IPA 附件。

## Phase 1 做了什么（2026-12-05）

- 研究了 Feather 的签名与安装做法，写在 `docs/research/feather-study.md`。
- 搭了 Xcode 工程架子：SwiftUI，iOS 16+，包名 com.haostudio.sign，
  证书 / 应用 / 设置三个 tab，只有占位界面，没有签名逻辑。
- 签名引擎、安装路子是下一腿（Phase 2），等看过研究结论再开。

## Phase 2 做了什么（2026-12-05）

- 许可证关过了：Zsign-Package fork（现址 claration/zsign，branch `package`）的 LICENSE 全文是标准 MIT（Copyright (c) 2026 zhlynn），和本地 submodule 副本一致；Zip 是 MIT（Copyright (c) 2015 Roy Marmelstein）；OpenSSL 是 Apache-2.0。三个都以 SPM 依赖引入，署名在应用内许可页。Feather 本体 GPL-3.0 的代码一行没抄。
- 签名引擎接好了：证书管理（.p12 + 描述文件导入、密码校验、过期显示、默认证书、钥匙串存密码）、IPA 导入（文件选择器 + 分享菜单“用 HAoSign 打开”）、签名流程（解包 → 清旧签名 → 按描述文件生成权限 → zsign 签名 → 验签 → 打包）、安装/导出（本机 HTTP 安装服务 + palera.in 清单 + itms-services；导出到“文件”用 TrollStore 装）。
- 安装路子定了：**AFC 配对安装砍掉了**——核实过，Feather 2.7.0 的远程配对仍要电脑生成配对文件（idevice_pair 是桌面程序；远程配对记录也要电脑发起），没有不用电脑的办法。**服务器安装先做 plain HTTP 版**（本机 127.0.0.1 服务 IPA + palera.in 托管清单）：要不要上 TLS（backloop.dev 证书）等真机实测再定——如果 iOS 26 拒收 http 的 IPA，再补 TLS。
- 没做的：插件注入（Ellekit 许可证未核实，v2）、换图标（v2）、多证书切换（v1 只认默认证书，签名页可以临时挑一个）。
- 只剩真机能验的：zsign 在 iOS 26 上真机签出来的应用能不能装、能不能启动（arm64e slice / SDK 26 的坑）；服务器安装在 iOS 26 上稳不稳；TrollStore 导出流程顺不顺。
