# iOS 打包经验台账

这份台账记录每次 GitHub Actions 构建的失败阶段、根因、修复方式和预防规则。后续写代码、改工程配置前，先遵守这里的规则，避免重复踩同一个坑。

## 已验证通过的流水线

| 运行编号 | 提交 | 结论 | 关键结果 |
|---|---|---|---|
| 48897311547 | a8a315073aaa18a05efff0ab26a34ce1ff12ce89 | 成功 | 已生成并上传未签名 IPA：`LocalAIApp-IPA` |

## 历史失败记录与沉淀规则

| 运行编号 | 失败阶段 | 根因 | 修复方式 | 以后必须遵守的预防规则 |
|---|---|---|---|---|
| 48886355251 | Swift 编译 | 目录工具字符串方法写法错误；视图表达式类型检查超时 | 拆分复杂表达式，修正路径扩展名处理 | SwiftUI 视图表达式保持简短；复杂计算拆成属性或函数；列表使用 `Identifiable` 结构体 |
| 48890628018 | Swift 编译 | `String` 类型误用 `deletingPathExtension`，该方法属于 `URL` | 先把 `source` 作为 `URL` 处理扩展名 | 路径操作统一走 `URL`；不要给 `String` 调用 URL 路径方法 |
| 48891054451 | Swift 编译 | 同上一问题的旧提交残留 | 随修复提交覆盖 | 推送前复查路径处理代码；确认本地改动没有旧写法残留 |
| 48891843430 | 归档打包 | `project.yml` 未显式告诉 Xcode 主 `Info.plist` 位置 | 补充 `INFOPLIST_FILE: Resources/Info.plist` | XcodeGen 工程必须显式声明主 `Info.plist`，不能只把文件放在资源目录 |
| 48892832992 | 属性列表解析 | `Info.plist` 中写入 XML 不支持的 `//` 注释 | 删除非法注释 | `Info.plist` 只能使用标准 XML 属性列表结构；禁止 `//`、`/* */` 注释 |
| 48893851429 | App Intents 元数据处理 | 归档阶段处理 Siri 快捷指令元数据时报无法解析 `Info.plist` | 骨架版停用 Intent 源码，并禁用 AppIntents 自动链接 | 第一版骨架不接 Siri Intent；需要恢复前先单独验证 App Intents 归档流程 |
| 48895431444 | 归档打包 | App Intents 问题已绕过，但归档报缺少 Bundle Identifier | 补目标级 `bundleId`，并在 `Info.plist` 写入 `CFBundleIdentifier` | XcodeGen 必须设置目标 `bundleId`；`Info.plist` 必须包含 `CFBundleIdentifier`、`CFBundleExecutable`、`CFBundlePackageType` |
| 48896216553 | 已取消 | 主人要求暂停，流水线主动取消，未形成有效结论 | 不把取消运行计入成功或失败结论 | 取消运行只记录状态；继续构建前以最新完成运行的日志为准 |

## 后续编码与打包检查清单

### Swift / SwiftUI

1. `SWIFT_VERSION` 为 5.0，不使用 Swift 5.7+ 简写；`guard let` 必须写完整条件与 `else` 分支。
2. 每个 `struct` 只能在一个 Swift 文件定义；避免同名类型拆分到多个文件导致重复定义。
3. 列表遍历使用 `Identifiable` 结构体，不使用命名元组 keypath 作为 ID。
4. Linux 云电脑没有 Swift/Xcode 工具链，不能本地编译验证；UI 与数据模型写法必须保持保守、标准。
5. `LocalizedKey` 枚举、视图引用、中英文 strings 文件三方必须一致；新增界面文案时先补枚举 case，再补两个字符串表，避免编译期找不到枚举成员。

### XcodeGen 工程配置

1. `project.yml` 在目标层级设置 `bundleId`。
2. 显式设置 `INFOPLIST_FILE`。
3. `Info.plist` 必须包含：
   - `CFBundleIdentifier` = `$(PRODUCT_BUNDLE_IDENTIFIER)`
   - `CFBundleExecutable` = `$(EXECUTABLE_NAME)`
   - `CFBundlePackageType` = `APPL`
4. 暂不引用空的 `AppIcon`；等提供 1024×1024 图标图片后再补图标集和工程配置。
5. 资源目录和字符串表要在首次成功打包后，检查 `.app` 内是否真实包含编译后的资源。

### GitHub Actions 打包

1. 第一版产物为未签名 IPA；不调用 `xcodebuild -exportArchive`，避免归档后再次进入签名和描述文件导出流程。
2. 归档使用无签名参数；归档成功后复制 `.app` 到 `Payload` 目录，再压缩为 `.ipa`。
3. runner 优先使用 `macos-15-intel`；arm64 标签可能排队，`macos-14` 已退役，不要使用。
4. 每次构建结束后，无论成功或失败，都要把运行编号、阶段、根因、修复和预防规则补充到本台账。

## 本次成功产物核对

- 运行编号：48897311547
- 产物名称：`LocalAIApp-IPA`
- IPA 内结构：`Payload/LocalAIApp.app/LocalAIApp`、`Info.plist`、`PkgInfo`
- 说明：当前为骨架版未签名 IPA；安装需要本人 Apple ID 侧载，免费 Apple ID 签名包通常有时限，到期后需要重签。

## 本地静态核验记录

- 核验时间：2026-12-12；本次只在 Linux VM 本地检查源码，未推送 GitHub，未触发 Actions。
- 已复核：`project.yml`、`Info.plist`、workflow 仍保持成功出包配置；Swift 版本保持 5.0；未使用 5.7+ 简写；类型名未发现重复定义。
- 本次修复：补回 `statusQueued`、`statusRunning` 两个缺失的 `LocalizedKey` 枚举成员；下载完成提示音跟随设置开关；通知权限先申请再排期；模板拼装结果写入 Projects 目录；本机文件清单纳入工程目录与媒体素材目录。
- 未完成编译验证：VM 无 Swift/Xcode 工具链；真正编译结果需后续 macOS runner 或本机 Xcode 构建确认。

## 2026-12-12 第六批配置侧复核

- workflow：继续使用 `macos-15-intel`；流水线仍为 XcodeGen → 无签名归档 → `Payload` 手动压缩 IPA，不调用 `xcodebuild -exportArchive`。
- `project.yml`：目标级 `bundleId`、`INFOPLIST_FILE`、`SWIFT_VERSION=5.0`、无签名编译参数保持不变。
- `Info.plist`：保留 `CFBundleIdentifier`、`CFBundleExecutable`、`CFBundlePackageType`；未添加非法 XML 注释。
- 本地化：源码引用的 `LocalizedKey` 枚举成员无缺失；中英文 strings 键与枚举保持一致。
- 台账规则：后续新增界面文案必须先补枚举 case，再同步补中英文字符串表；新增类型必须单文件定义；路径操作统一走 `URL`。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第十一、十二批衔接复核

- 第十一批：模型加载后保留 prediction 调用位置；附件移除时释放临时文本缓存；取消下载时清理断点续传残留数据；设置页展示临时文本缓存条数。
- 第十二批：音频素材目录纳入本机文件清单与模板页素材扫描；图片、视频、音频、导出目录统一归类。
- 检查规则保持不变：新增界面文案先补 `LocalizedKey` 枚举，再同步中英文 strings；类型单文件定义；路径操作统一走 `URL`；Swift 5.0 保守写法。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第十五、十六批衔接复核

- 第十五批：聊天气泡与代码卡片补充长按复制菜单；浏览器动作增加表单提交类型与摘要。
- 第十六批：模型加载失败前先清空已加载状态；下载重试仅限失败或取消任务并清理旧断点数据；任务保存目录优先使用记录中的目录。
- 检查规则保持不变：新增界面文案先补 `LocalizedKey` 枚举，再同步中英文 strings；类型单文件定义；路径操作统一走 `URL`；Swift 5.0 保守写法。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第十九至二十四批衔接复核

- 第十九批：脚本源码字符统计；模板占位符参数清单提取。
- 第二十批：代码块总字符数统计；字符量统一格式化入口。
- 第二十一批：确认弹窗已选值读取；后台串行文件写入队列。
- 第二十二批：JSON 持久化条目数读取；危险色占位规范。
- 第二十三批：待排期通知条数查询；最近构建记录入口。
- 第二十四批：定位授权判断；构建记录结束状态标记。
- 检查规则保持不变：新增界面文案先补 `LocalizedKey` 枚举，再同步中英文 strings；类型单文件定义；路径操作统一走 `URL`；Swift 5.0 保守写法。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第八十至八十六批衔接复核

- 第八十批：后台队列补充标识字符数；第八十一批：本机模型文件补充总字节数；第八十二批：对话附件补充文件总字节数；第八十三批：构建日志摘要补充总字符数；第八十四批：本机模板文件补充总字节数；第八十五批：本机脚本文件补充总字节数；第八十六批：浏览器链接标题与下载失败原因补充总字符数。
- 复核范围：`project.yml`、workflow、`Info.plist`、中英文 strings 键与 `LocalizedKey` 枚举保持一致；配置仍沿用已验证成功的无签名 IPA 打包流水线。
- 检查规则保持不变：新增界面文案先补 `LocalizedKey` 枚举，再同步中英文 strings；类型单文件定义；路径操作统一走 `URL`；Swift 5.0 保守写法。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第八十七至一百一十二批衔接复核

- 第八十七至一百零八批：公共模型、思考步骤、构建记录、文件清单、素材、脚本、模板、下载任务与浏览器状态陆续补齐计数、字符数、数量和汇总字节数等只读辅助属性；模板占位符扫描已改为纯 `String.range(of:)` 区间扫描，避免正则反斜杠转义影响编译。
- 第一百零九批：浏览器控制器补充当前地址字符数与最近动作摘要字符数；第一百一十批：代码编辑器补充语言标识与本机路径字符数；第一百一十一批：模型管理器补充加载错误字符数；第一百一十二批：对话状态补充代码块数量与确认问题字符数汇总；第一百一十三至一百一十五批：代码编辑视图、设置页、模型模板页、语言选项与通知文案补充元信息字符数。
- 复核范围：`LocalizedKey` 引用无缺失；类型名未发现重复定义；已推送文件的远端 blob SHA 与本地 blob SHA 逐项比对一致。
- 检查规则保持不变：新增界面文案先补 `LocalizedKey` 枚举，再同步中英文 strings；类型单文件定义；路径操作统一走 `URL`；Swift 5.0 保守写法。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 Actions 账单阻塞记录

- 最新运行：`48932717283`，分支 `main`，提交 `2485b2cb3d1b20e5d7c0782fafcef7d3e804bf5e`；同批次最近运行均在 2 至 3 秒内失败。
- 失败阶段：作业未启动，Checkout、XcodeGen、xcodebuild、归档和 IPA 打包步骤均未执行；日志中没有 Swift 编译错误或产物路径错误。
- 根因：GitHub 账户注解提示最近付款失败，或 Actions 支出限额需要提高；作业因账单额度限制未分配 runner，不属于代码编译错误。
- 修复方式：需账户所有者进入 GitHub `Settings → Billing & plans`，处理付款方式、补足额度或提高 Actions 消费限额；代码仓库侧无法绕过该限制。
- 预防规则：作业无步骤且数秒内失败时，先读取 ANNOTATIONS；只有步骤已进入 `Generate Xcode Project` 或 `Build and Archive` 后，才按 Swift/Xcode 日志定位代码问题。
- 当前静态复核：`LocalizedKey` 引用无缺失、类型名未发现重复定义、括号数量无差异；真实编译仍需 runner 启动后由 macOS Xcode 构建确认。

## 2026-12-12 第一百一十六批静态复核

- 补充脚本总数、浏览器脚本总数、下载任务总数、模板总数四个只读汇总属性；未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增属性名未在同一类型内重复定义；循环局部变量不计入类型属性。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百一十七批静态复核

- 对话状态补充用户消息、助手消息、已完成思考步骤、执行中思考步骤、待执行思考步骤五个只读计数属性；未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增属性名未在同一类型内重复定义；循环局部变量不计入类型属性。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百一十八批静态复核

- 模板管理器补充全部模板占位符总数只读汇总属性；未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增属性名未在同一类型内重复定义；循环局部变量不计入类型属性。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百一十九批静态复核

- 模型管理器补充活动模型名称字符数与已加载模型数量只读汇总属性；未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增属性名未在同一类型内重复定义；循环局部变量不计入类型属性。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十批静态复核

- 下载管理器补充等待、已暂停、已取消任务数量只读汇总属性；未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增属性名未在同一类型内重复定义；循环局部变量不计入类型属性。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。
