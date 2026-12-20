# ASMRer

<p align="center">
  <img src="docs/icon.png" width="128" alt="ASMRer icon">
</p>

macOS 桌面版 ASMR.ONE 播放器，使用 SwiftUI 编写。界面与接口行为参考 ASMR.ONE 的
VS Code 扩展，但是一个完全原生的 macOS 应用：不需要浏览器或 WebView。

## 功能

- Apple Music 风格界面：可完全收起的侧栏、首页 Hero 轮播与横向货架、专辑式作品页、
  全屏播放与歌词模式、播放队列面板、常驻迷你播放器、分组式设置面板
- 推荐、最新、热门目录，以及按关键词、社团、声优、标签、价格筛选的搜索
- 作品详情：RJ 号、音轨与字幕、相似作品、DLsite 评论数量/查看与翻译、资源预览、封面裁剪
- 播放器：播放队列、随机播放、循环模式、倍速、音量、字幕时间轴、AirPlay 输出
- 菜单栏常驻：播放控制、随机/循环、音量、定时停止、打开窗口、设置与退出
- 收藏、列表、播放历史、下载、本地文件与统计
- 账号登录/注册、访客模式、代理自动探测与手动配置
- 本地 HTTP 媒体代理（`Network.framework`），负责 Range 请求、缓存与代理转发
- 字幕文件编码自动识别（UTF-8/16、Shift_JIS、EUC-JP、ISO-2022-JP、GB18030、Big5、EUC-KR…）
- 浅色/深色外观、七种强调色，内置简中/繁中/英文/日文界面

## 系统要求

- macOS 14 (Sonoma) 或更高版本
- Apple Silicon 或 Intel Mac（发行包为通用二进制）

## 安装

从 [Releases](https://github.com/fireinrain/ASMRer/releases) 下载
`ASMRer-<version>-macos-universal.zip` 或 `.dmg`，解压后把 `ASMRer.app`
拖进「应用程序」。

发行包使用 ad-hoc 签名，没有 Apple Developer ID。首次打开如果提示
「无法验证开发者」，请右键点击应用选择「打开」，或执行：

```sh
xattr -dr com.apple.quarantine /Applications/ASMRer.app
```

## 从源码构建

需要 Xcode 16 或对应的 Swift 6 工具链。

```sh
swift build            # debug 构建
swift run              # 直接运行
swift build -c release # release 构建
```

项目是纯 SwiftPM 可执行包，没有 `.xcodeproj`，可以直接用 Xcode 打开
`Package.swift`。

## 测试

```sh
swift test
```

测试覆盖 API 解码、媒体代理路由/安全/Range/缓存、字幕解析、代理探测等。
账号相关测试需要凭据，未设置时自动跳过：

```sh
ASMRER_TEST_USER=your-name ASMRER_TEST_PASSWORD=your-password swift test
```

## 打包发行

```sh
VERSION=2.0.0 BUILD_NUMBER=1 ./Scripts/package-app.sh
```

脚本会分别构建 arm64 与 x86_64 两个切片，用 `lipo` 合成通用二进制，组装
`ASMRer.app`（含 Info.plist、图标与资源包），ad-hoc 签名，并在 `dist/`
生成 zip 与 dmg。

图标由脚本绘制，修改参数后重新生成：

```sh
swift Scripts/make-icon.swift
```

## 发布流程

`.github/workflows/release.yml` 在推送 `v*` 标签时自动打包并创建 GitHub
Release；也可以在 Actions 页面手动触发（只上传构建产物，不发版）。

```sh
git tag v2.0.0
git push origin v2.0.0
```

## 项目结构

```
Sources/ASMRer
├── App/        应用入口、菜单命令、AppDelegate
├── Core/       全局状态 AppModel、设置、主题、国际化
├── Models/     接口数据结构
├── Net/        API 客户端、HTTP、媒体代理、下载
├── Player/     PlayerController 状态机、字幕解析
├── Store/      本地持久化
├── Views/      SwiftUI 界面
└── Resources/  本地化词典、图标
Tests/ASMRerTests  接口、媒体、字幕、代理与账号测试
Scripts/             图标生成与打包脚本
```

## 数据与配置

本地数据保存在 `~/Library/Application Support/ASMRer/`（设置、缓存、
下载、播放历史等），登录凭据存放在系统钥匙串。

网络默认跟随系统代理，也可以在「设置 → 网络」中手动填写代理地址。

## 致谢

- 界面与接口行为参考 ASMR.ONE 的 VS Code 扩展
- 内容与数据来自 [asmr.one](https://asmr.one)
- DLsite 评论数据来自 DLsite

## 许可证

[MIT](LICENSE) © 2026 fireinrain
