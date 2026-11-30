# Import2Healthapp

把 iPhone“健康”App 导出的数据（`导出.zip` / `export.zip`）重新写回“健康”的工具，用来把**另一个 Apple ID 的健康数据导入当前账号**。

支持 iPhone（iOS 17+）和 iPad（iPadOS 17+，Apple 从 iPadOS 17 起才在 iPad 上提供“健康”）。

没有 Mac、没有付费开发者账号也能用：代码放到 GitHub，用 GitHub 提供的云端 Mac 编译出 `.ipa`，再在 Windows 上用 Sideloadly 装到手机。

---

## 一、它能做什么、不能做什么

**能导入：**
- 步数、距离、能量、心率、心率变异性、血氧、呼吸、体重、体脂、体温、血糖、睡眠、正念、月经等绝大多数“数量型”和“分类型”数据
- 血压（作为收缩压+舒张压成对记录导入，健康 App 里显示正常）
- 体能训练：类型、起止时间、暂停/分段事件、室内/室外，训练期间的能量、距离、心率会挂到训练上（“健身”App 里能看到）
- 运动路线（GPS 轨迹，来自导出包里的 `workout-routes` 文件夹）
- 每条记录的原始设备信息（设备名、型号、系统版本）

**不能导入（Apple 不允许第三方 App 写入）：**
- 活动圆环每日汇总、锻炼分钟数、站立小时、站立时间
- 心电图（ECG）、高/低心率通知、心律不齐通知、心肺适能通知、步行稳定性
- 个人资料（生日、性别、血型）、临床健康记录
- 具体被系统拒绝的类型，App 会在申请权限时自动探测并跳过，写在日志里

**必须知道的副作用：**
1. **来源会变成“Import2Healthapp”**。第三方 App 无法冒充 Apple Watch / iPhone 作为来源。原始来源名称保存在每条记录的元数据 `I2HOriginalSource` 里。
2. **同一来源内不再自动去重**。原本 iPhone 和手表同时记录的步数，“健康”会按来源优先级只算一份；导入后它们都属于“Import2Healthapp”这一个来源，会被重复相加。所以本工具自带了“多来源去重”（默认开启），按你设定的来源优先级，把低优先级来源与高优先级来源重叠的部分按比例扣除（与“健康”的做法近似，不是完全一致）。
3. **两个账号同一时期的数据会重复**。如果两个 Apple ID 曾经在同一段时间、用同一块手表/同一台手机记录，那段时间的数据当前账号里已经有了。请用“日期范围”或“数据来源”把这段排除。

**撤销：** 健康 App → 右上角头像 → 隐私下的“App” → Import2Healthapp → “删除来自‘Import2Healthapp’的所有数据”。一键删除本工具写入的全部数据，不影响其它数据。

---

## 二、编译出 IPA（在 GitHub 云端完成）

**最简单：** 直接到仓库的 [Releases](https://github.com/lucere30/Import2Healthkit/releases) 页面下载最新的 `Import2Healthapp.ipa`，跳过本节，看第三节安装。下面是自己重新编译的方法。

1. 注册/登录 GitHub，新建一个仓库，建议选 **Private（私有）**。
2. 把本文件夹（`Import2Healthapp`）里的**全部内容**上传到仓库根目录。
   - 最简单：仓库页面点 “uploading an existing file”，把文件夹里的所有文件和子文件夹（包括 `.github` 文件夹）拖进去，点 Commit。
   - 注意上传后仓库根目录应能直接看到 `project.yml`、`.github`、`Import2Healthapp` 这几项。
3. 打开仓库的 **Actions** 页面。如果提示需要启用，点启用。
4. 左侧选 **Build IPA** → 右侧 **Run workflow**。大约 5–10 分钟。
5. 完成后点进这次运行，页面底部 **Artifacts** 里下载：
   - `Import2Healthapp-ipa`（解压后得到 `Import2Healthapp.ipa`）——安装用
   - `Import2Healthapp-xcodeproj`——生成好的 Xcode 工程，以后有 Mac 可以直接打开
   - `build-log`——编译日志，编译失败时把它发给我

**发布新版本到 Releases：** 打开仓库的 Actions → Build IPA → Run workflow，在“要发布的版本号”里填 `v1.0.1` 这样的版本号再运行，编译完成后会自动创建 Release 并附上 IPA。发布说明取自 `release-notes/<版本号>.md`（可选，没有则自动生成）。也可以在网页上直接发布一个 Release，编译流程会把 IPA 附加上去。

> 编译失败的话，把 `build-log` 里带 `error:` 的几行发给我即可修。这套代码在我这边做过语法检查和逻辑测试，但没法在真实 Xcode 上编译验证。

---

## 三、装到 iPhone（Windows + Sideloadly + 免费 Apple ID）

1. 电脑上安装 Sideloadly（sideloadly.io）。它要求 **从苹果官网下载的 iTunes 和 iCloud**，不能是微软商店版；装过商店版的要先卸载。
2. 用数据线连接 iPhone，手机上点“信任此电脑”。
3. 把 `Import2Healthapp.ipa` 拖进 Sideloadly，填 Apple ID（可以用小号），点 Start。
4. iPhone 上：
   - 设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID 开发者证书
   - 设置 → 隐私与安全性 → 开发者模式 → 打开，按提示重启并确认
5. 打开“Import2Healthapp”。第一栏“环境检查”显示绿色 **HealthKit 可用** 才能继续。

免费 Apple ID 的限制：App 7 天后无法打开（重新用 Sideloadly 装一次即可，已导入的数据不受影响）；同时最多 3 个侧载 App。

### ⚠️ 关于 HealthKit 权限（需要你实测）

Apple 开发者论坛上有开发者用免费的个人团队（Personal Team）开发带 HealthKit 的 App，说明免费账号可以使用 HealthKit（我没能在 Apple 的能力对照表里逐字核实）。编译脚本已经把 HealthKit 权限写进了 App 签名。但**侧载工具重新签名时是否会把 HealthKit 一起申请进描述文件，我没有查到可靠的说法**。

- 如果“环境检查”显示 **HealthKit 可用** → 一切正常。
- 如果显示 **HealthKit 不可用 / Missing entitlement** → 说明这次签名没带上 HealthKit。可以：
  1. 在 Sideloadly 的高级选项里检查是否有保留/添加权限（entitlements）的设置；
  2. 换一个会按 App 自带权限去申请的侧载工具再试（例如 AltStore / SideStore 等），具体是否支持 HealthKit 同样需要实测；
  3. 告诉我错误信息，我们再想办法。

---

## 四、准备数据并导入

1. **在旧账号的设备上导出**：健康 App → 右上角头像 → 导出所有健康数据 → 存到“文件”。
   你已经有 205 MB 的 zip，这步可以跳过。
2. **把 zip 放到要导入的 iPhone 上**（AirDrop、iCloud 云盘、数据线均可）。
3. 在“文件”App 里**点一下 zip 解压**，得到 `apple_health_export` 文件夹。里面通常有两个文件、两个文件夹：
   - `导出.xml` / `export.xml`：全部健康数据 → **导入**
   - `workout-routes`：运动路线（GPX）→ **随体能训练一起导入**
   - `导出_cda.xml` / `export_cda.xml`：同一批数据中一部分的另一种格式（CDA 临床文档）→ 不需要
   - `electrocardiograms`：心电图（CSV）→ Apple 只允许读取，**无法导入**
   - 205 MB 的 zip 解压后通常有几 GB，确保手机空间足够。
   - 建议把这个文件夹**移到“我的 iPhone”**里，不要留在 iCloud 云盘（云盘里的文件可能没下载到本地，读取会很慢或失败）。
4. 打开“Import2Healthapp”：
   1. **选择解压后的导出文件夹** → 选中 `apple_health_export`
   2. **扫描文件**（几 GB 的文件大约需要几分钟）
   3. 查看概况，进入 **数据来源**：
      - 关掉不想导入的来源（例如两个账号共用过的设备）
      - 点“编辑”拖动排序，**越靠上优先级越高**（一般手表在前、手机在后）
   4. 进入 **数据类型**：默认已选好全部可写入的类型
   5. 需要的话设置 **日期范围**
   6. **开始导入** → 系统弹出健康授权界面 → 点“全部打开” → 允许
5. 导入期间：
   - **保持 App 在前台、不要锁屏**（App 会自动阻止自动锁屏；锁屏后 HealthKit 不可写，App 会等待解锁后继续）
   - 可以随时点“暂停/取消”，下次打开选同一个文件夹、选项不变，会出现“从上次中断处继续”
6. 结束后查看结果和日志。日志在 文件 App → 我的 iPhone → Import2Healthapp。

**建议先试小范围**：第一次可以只选一两个类型、或只选一个月的日期范围试导入，确认健康 App 里显示正常，再全量导入（不满意可以用上面的“撤销”方法删掉重来）。

---

## 五、关于 iOS 27.3 beta

我无法在 iOS 27 测试版上实机测试。测试版的 HealthKit 行为可能变化，也可能有新的数据类型——不认识的类型会被跳过并记入日志，不会导致崩溃。遇到问题请把日志发给我。

---

## 六、工程结构

```
project.yml                       XcodeGen 工程描述（云端据此生成 .xcodeproj）
.github/workflows/build-ipa.yml   GitHub Actions 云端编译脚本
Import2Healthapp/
  Import2Healthapp.entitlements        HealthKit 权限
  App/                            界面（SwiftUI）和视图模型
  Engine/
    ExportScanner.swift           第一遍：流式扫描，统计 + 建立去重/训练索引
    ExportSanitizer.swift         原文件格式有瑕疵时生成修复副本
    ImportEngine.swift            第二遍：流式解析并写入 HealthKit（批量保存、出错二分定位、断点续传）
    HealthAuth.swift              权限检查与申请（自动剔除不可写类型）
    GPXRouteParser.swift          运动路线解析
    ImportLog.swift               日志
  Model/Mappings.swift            导出文件字符串 ↔ HealthKit 常量映射
  Util/                           时间解析、设备/元数据转换、区间计算
  Support/I2HObjC.h/.m             捕获 HealthKit 抛出的 Objective-C 异常，防止闪退
```

技术要点：
- 用流式 XML 解析，不会把几 GB 的文件读进内存
- 每 1000 条批量保存；某批失败时自动二分拆开找到具体出错的记录，元数据不被接受时去掉元数据再试
- 每条记录写入 `HKMetadataKeySyncIdentifier`（由原始内容算出），便于识别本工具导入的数据
- 进度每批保存一次，支持断点续传；训练期间尚未随训练保存的明细在续传时会重新收集

---

## 七、常见问题

- **导出文件格式有瑕疵**：部分 iOS 版本导出的 export.xml 不是合法 XML（开头的 DTD 写错、夹带不可见字符 `\x0b`、iOS 16 把 endDate 写成第二个 startDate）。扫描遇到这种情况会**自动生成修复副本并重新扫描**，需要与原文件差不多大的空余空间；导入成功后副本会自动删除。如果修复后仍失败，把报错信息发给我。
- **导入很慢**：瓶颈在 HealthKit 写入速度，几百万条记录可能需要几十分钟到一两个小时。保持亮屏即可，中途可暂停续传。
- **健康 App 里步数比原来多/少**：检查“数据来源”的优先级和勾选；也可能是两个账号同一时期的数据重复，用日期范围排除后删除重导。
