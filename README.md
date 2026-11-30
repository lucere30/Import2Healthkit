# Import2Healthapp

把 iPhone“健康”App 导出的数据（`导出.zip` / `export.zip`）写回“健康”，例如把另一个 Apple ID 的健康数据导入当前账号。支持 iPhone（iOS 17+）和 iPad（iPadOS 17+）。

## 安装

1. 从 [Releases](https://github.com/lucere30/Import2Healthkit/releases) 下载 `Import2Healthapp.ipa`。
2. 用 [Sideloadly](https://sideloadly.io) 以自己的 Apple ID 签名安装（Windows 需官网版 iTunes 和 iCloud，非微软商店版）。
3. 设备上：设置 → 通用 → VPN 与设备管理 → 信任证书；设置 → 隐私与安全性 → 开发者模式 → 打开并重启。
4. 打开 App，“环境检查”显示绿色 **HealthKit 可用** 即可。若显示不可用，说明侧载工具签名时没有带上 HealthKit 权限，请换工具或提 issue。

免费 Apple ID 签名的 App 7 天后需重装（已导入的数据不受影响）。

## 使用

1. 在“文件”App 中解压导出的 zip，得到 `apple_health_export` 文件夹，建议放在“我的 iPhone”而非 iCloud 云盘。
2. 在 App 中选择该文件夹 → 扫描 → 选择来源、类型、日期范围 → 开始导入 → 在授权界面允许写入。
3. 导入期间保持 App 在前台；可随时暂停，下次选同一文件夹、相同选项可从断点继续。

建议先导入一个月的数据试试。

| 导出内容 | 处理 |
|---|---|
| `导出.xml` / `export.xml` | 导入 |
| `workout-routes/` | 随体能训练导入 |
| `导出_cda.xml` / `export_cda.xml` | 不需要（同一批数据的子集） |
| `electrocardiograms/` | 无法导入（Apple 只允许读取） |

**撤销：** 健康 App → 头像 → App → Import2Healthapp → 删除所有数据。

## 须知

- **不能导入：** 活动圆环汇总、锻炼分钟数、站立小时、心电图、个人资料等 Apple 不允许第三方写入的类型。
- **来源会变成 Import2Healthapp。** 原始来源名称保存在元数据 `I2HOriginalSource` 中。
- **重复计数：** 导入后所有数据同属一个来源，“健康”不再按来源去重。App 默认按你设定的来源优先级扣除重叠部分（例如 iPhone 与手表同时记录的步数）。两个账号同一时期的数据请用日期范围或来源排除。
- **格式有瑕疵的导出文件**（DTD 错误、非法字符、重复属性）会自动生成修复副本后再扫描，需要与原文件相当的空余空间。

## 编译与发布

无需 Mac，GitHub Actions 云端编译（XcodeGen + Xcode）：

- 推送到 `main`：编译（只改文档时跳过），IPA 在该次运行的 Artifacts 中。
- Actions → Build IPA → Run workflow，填写版本号（如 `v1.0.1`）：编译并发布 Release；发布说明取自 `release-notes/<版本号>.md`（可选）。
- 有 Mac 时：`brew install xcodegen && xcodegen generate`，再用 Xcode 打开。

## 代码结构

```
project.yml                  XcodeGen 工程描述
Import2Healthapp/
  App/                       SwiftUI 界面
  Engine/                    扫描、修复、导入、权限、GPX 路线、日志
  Model/Mappings.swift       导出字符串 ↔ HealthKit 常量
  Util/                      时间解析、元数据转换、区间计算
  Support/                   捕获 HealthKit 的 Objective-C 异常
design/AppIcon.svg           图标源文件
```
