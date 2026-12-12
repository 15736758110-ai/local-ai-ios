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
4. `AppIcon.appiconset` 必须包含实际 `1024x1024` PNG；`project.yml` 同步设置 `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`，空图片集会在主屏幕显示白色图标。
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

## 2026-12-12 第一百二十一批静态复核

- 浏览器动作改为结构化记录：保存动作类型、目标链接、页面选择器、有效性和执行摘要；补充记录总数、有效数、无效数及链接、选择器、摘要字符汇总；对话状态暴露动作记录与无效记录计数。
- 未新增界面文案，未改动打包配置；浏览器上下文回喂最近五条动作记录，便于下一轮模型识别缺少链接或选择器的无效指令。
- 本地检查：括号数量无差异；新增 `BrowserActionRecord` 类型未在其他文件重复定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十二批静态复核

- 模板拼装补充参数完整性闭环：计算缺失参数名与数量、拼装结果残留占位符数量，并判断拼装结果是否完整；`projectName` 由工程名自动填入，不计为缺失参数。
- 未新增界面文案，未改动打包配置；模板结果仍需后续接入工程代码生成与保存流程。
- 本地检查：括号数量无差异；未新增类型定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十三批静态复核

- 模型请求接入下载任务状态：下载器提供任务总数、进行中、已完成、失败或取消状态摘要；请求组装时加入下载上下文，对话状态暴露进行中、已完成、失败或取消计数。
- 未新增界面文案，未改动打包配置；下载状态仅作为模型上下文，不改变后台下载执行逻辑。
- 本地检查：括号数量无差异；未新增类型定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十四批静态复核

- Core ML 推理适配补充输入 / 输出特征映射预留：新增 `MLFeatureBinding` 记录特征名称、类型、映射状态和备注；模型管理器可登记输入输出绑定，并统计已映射、未映射数量与特征名称字符数；`predictionReady` 只作为适配条件预留。
- 未接入真实 prediction 调用，未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增类型未在其他文件重复定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十五批静态复核

- 模板生成结果补充本机文件元信息：成功保存工程后记录最近生成工程名、代码内容、文件路径和生成次数；补充是否已有生成工程及名称、代码、路径字符汇总，供后续代码编辑和提交流程衔接。
- 未新增界面文案，未改动打包配置；工程文件仍为单个 Swift 预览文件，完整多文件工程生成留待后续批次。
- 本地检查：括号数量无差异；未新增类型定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。


## 2026-12-12 第一百二十七批静态复核

- 流式入口继续预留：模型管理器新增 `replyStream(for:onFragment:completion:)`，当前骨架仍调用完整兜底回复；对话状态补充最后一条助手消息缓冲字符数。
- 新增本机仓库改动记录模型与管理器：保存相对路径、新增 / 修改 / 删除类型、代码字符数、提交说明和时间，支持按类型统计与待提交字符规模估算；未接入真实 GitHub 网络提交和鉴权。
- 本地检查：括号数量无差异；新增类型未在其他文件重复定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百二十八批静态复核

- 模板拼装结果补齐多文件工程保存结构：新增 `GeneratedProjectFile` 记录相对路径、代码内容和语言；模板管理器可把多个生成文件写入同一 Projects 工程目录，并保留单文件 `ContentView.swift` 兼容入口；补充文件数量、代码字符与路径字符汇总，同时校验相对路径不含上级目录跳转。
- 未接入完整 Xcode 工程文件生成、界面文件选择或真实 GitHub 网络提交；未改动打包配置。
- 本地检查：括号数量无差异；新增类型未在其他文件重复定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十八批静态复核

- 模板生成结果接入模型请求上下文：请求新增本机生成工程段落，携带工程名、文件路径和代码预览；对话页注入模板管理器，新一轮请求可读取最近生成记录。
- 多文件工程生成预留：新增 `GeneratedProjectFile` 记录相对路径、代码内容和语言；模板管理器支持按安全相对路径写入多文件，保留单文件兼容入口，并统计生成文件数量与代码规模。
- 未接入真实工程目录打包、模型代码合并或 GitHub 网络提交；未新增界面文案，未改动打包配置。
- 本地检查：括号数量无差异；新增类型未在其他文件重复定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-12 第一百二十九批静态复核

- Core ML 输出解析预留：模型管理器统一通过代码块解析器把输出文本转为结构化回复，便于后续从 prediction 输出特征拆分文字、代码块和浏览器动作。
- 输入特征准备预留：模型已加载且输入输出映射完成时，按已映射输入特征准备请求文本字典，并统计输入字段数量与文本字符数；尚未构造真实 `MLFeatureProvider` 或调用 prediction。
- 本地检查：括号数量无差异；未新增类型定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百三十批静态复核

- 本机仓库改动记录接入模板生成流程：应用入口注入 `RepositoryChangeManager`；模板拼装保存成功后，把生成文件批量登记为新增待提交改动，并附带工程名说明。
- 未接入真实 GitHub 网络提交、鉴权或远程分支合并；记录仍只保存在本机 JSON。
- 本地检查：括号数量无差异；未新增类型定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百三十一批静态复核

- 新增生成工程清单模型 `GeneratedProjectManifest`：记录工程名、文件列表、生成时间、文件数量、代码与路径字符规模；模板保存多文件时同步写入 `manifest.json`，并记录清单路径。
- 清单只作为后续完整 Xcode 工程生成的本机索引；尚未生成 `project.yml`、Xcode 工程文件、资源引用或可编译目录结构。
- 本地检查：括号数量无差异；新增类型未在其他文件重复定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百三十二批静态复核

- 多文件生成前补充校验：检查空路径、不安全路径跳转、空文件内容和重复路径；发现问题时中止写入，并保存问题清单与字符规模统计。
- 校验只覆盖本机生成文件清单；尚未校验 Swift 语法、模块依赖、Xcode 工程完整性或资源引用。
- 本地检查：括号数量无差异；未新增类型定义；未使用 Swift 5.7+ 简写。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百三十三批静态复核

- Core ML 预测入口补充文本特征对接：适配条件满足时，由已映射文本输入构造 `MLDictionaryFeatureProvider`，调用模型 prediction，并从已映射文本输出特征提取回复；非字符串输出特征仍留待具体模型适配。
- 流式回调接入对话状态：模型完整回复生成后，先通过片段回调追加到最后一条助手消息，再回传结构化回复；当前仍为整段片段，尚未做到逐 token 输出。
- 本地检查：39 个 Swift 文件；括号平衡、类型重复定义、Swift 5.7+ `guard let` 简写检查通过。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百三十四批静态复核

- 模板生成子工程补充 `project.yml` 配置骨架：保存生成文件时同时写入 XcodeGen 配置文件，并把配置文件纳入工程清单；入口文件、资源引用和完整 `.xcodeproj` 产物仍未生成。
- 修正 Core ML 字符串输出特征读取：当前 SDK 的 `stringValue` 为非可选 `String`，直接按文本类型读取并判空，不再做可选绑定。
- 本地检查：39 个 Swift 文件；括号平衡、类型重复定义、Swift 5.7+ `guard let` 简写检查通过。
- 仍未完成编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以 macOS runner 或本机 Xcode 构建为准。

## 2026-12-13 第一百三十七批：恢复模型管理实现类结构

- 对齐远端后复核发现：`ModelManager` 的 `final class` 实现体缺失，协议内默认方法引用了不存在的 `loadedModel`、`store` 等成员；本地完整实现已恢复。
- 保留远端 CI 改动：Homebrew 自动更新、清理与分析上报关闭；保留 `Data.write(to:options:)` 的 JSON 清单写文件修复。
- 本地检查：39 个 Swift 文件；括号平衡、类型重复定义、Swift 5.7+ `guard let` 简写检查通过。
- 仍未完成本地编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以下一次 macOS Actions 为准。

## 2026-12-13 第一百三十八批：成功基线经验与标量输出适配

- 成功基线：Actions 运行 `49004615450` 全步骤成功，产物 `LocalAIApp-IPA` 大小 263971 字节；XcodeGen 改走官方 release 通用二进制，不再依赖 Homebrew 源码编译。
- 编译规则沿用：转义后台闭包内访问实例成员必须显式写 `self.`；`Data.write` 只使用 `options:`，不能带 `atomically:` 或 `encoding:`；字符串写文件才使用 `String.write(to:atomically:encoding:)`。
- 本轮改动：Core ML 输出除字符串外，补充 `.int64` 与 `.double` 标量到普通文本的转换；图像、多维数组、字典、序列仍跳过并留待具体模型适配。
- 本地检查：39 个 Swift 文件；括号平衡、类型重复定义、Swift 5.7+ `guard let` 简写检查通过。
- 仍未完成本地编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以下一次 macOS Actions 为准。

## 2026-12-13 第一百三十九批：模型描述自动适配、动作解析与模板入口补齐

- 模型加载后读取 `modelDescription`，自动登记字符串输入和字符串/整数/浮点标量输出；其他图像、数组、字典、序列特征保留为未适配状态，不阻断可用文本模型的 prediction。
- 模型回复解析新增 JSON 浏览器动作解码；字段缺失或动作类型不合法时跳过，不影响正文与代码块展示。
- 模板生成工程缺少 `ContentView.swift` 或 App 入口时，补入最小 SwiftUI 骨架文件；完整 `.xcodeproj` 产物、资源引用和 App 内 GitHub 网络提交仍留待后续批次。
- Actions 运行 `49005975414` 编译失败，根因为当前 SDK 的 `MLFeatureType` 没有 `.bool` 成员；已删除该分支，布尔语义如需适配应结合具体模型约束处理。
- 预防规则：Core ML 枚举只使用 `string`、`int64`、`double`、`multiArray`、`dictionary`、`image`、`sequence`、`state`、`invalid` 与 `@unknown default`；当前 SDK 没有 `bool` 成员，不猜测平台未提供的枚举成员。
- 本地检查：39 个 Swift 文件；括号平衡、类型重复定义、Swift 5.7 可选绑定简写检查通过。
- 仍未完成本地编译验证：VM 无 Swift/Xcode 工具链；真实编译结果以下一次 macOS Actions 为准。

## 2026-12-13 第一百四十批：内置本地化字典与设置页分组

- 本地化改为 Swift 内置中英文字典，不再依赖主 Bundle 字符串表是否命中；设置语言切换时同步写入 `LocalizedKey.currentLanguage`，由 SettingsStore 的 ObservableObject 驱动视图刷新。
- 根视图按语言标识重建，保证切换语言后全部 Tab 立即读取新语言字典，不保留旧界面缓存。
- 设置页首项改为“语言”，其次为“外观”“通用”“脚本管理”；新增语言、外观、通用、脚本管理、显示浏览器页面文案键。
- 初始化阶段不得直接读取 `self.appLanguage`；先用局部常量保存所选语言，再赋值发布属性和静态语言字典，避免“存储属性未初始化前访问 self”编译错误。
- 本地检查：69 个本地化键在枚举、中英文字典和字符串表之间一致；39 个 Swift 文件括号平衡、类型无重复、未发现 Swift 5.7 简写。
- Actions 运行 `49006535603` 继续失败，根因为 `SettingsStore.init` 在全部存储属性初始化前读取 `self.appLanguage`；修复为先使用局部常量 `selectedLanguage`，再赋值发布属性和静态语言字典。
- 本轮复核：工作流 `macos-15-intel`、XcodeGen 官方二进制、无签名归档、`SWIFT_VERSION=5.0`、Bundle ID 与成功基线一致；两次失败均为源码枚举成员和初始化顺序问题，不是流水线参数漂移。

## 2026-12-13 第一百四十一批：初始化顺序修复与 Core ML 枚举补全，云端出包成功

- Actions 运行 `49006819342`（提交 `1d8e922`）全步骤成功，产物 `LocalAIApp-IPA` 压缩包 281,131 字节，解包后 IPA 281,557 字节。
- 已校验产物：Bundle ID 为 `com.localaiapp.LocalAIApp`，最低 iOS 16.0，可执行文件为 ARM64 Mach-O；归档与未签名 IPA 打包、上传步骤均成功。
- 本次编译错误闭环：`MLFeatureType` 删除不存在的 `.bool`，补全 `.state`、`.invalid`；`SettingsStore.init` 改为局部语言常量，避免初始化阶段访问未完成初始化的 `self`。
- 预防规则：新增 Core ML 分支前先对照 Apple 当前 SDK 枚举文档；类初始化器内赋值发布属性时，先落局部值，再写属性和静态状态，不通过 `self.属性` 回读。
- 仍未在本机完成 Xcode 编译验证：VM 无 Swift/Xcode 工具链；后续改动仍以 macOS Actions 的 Build and Archive 日志为准。

## 下一批次固定成功基线（运行 `49007134771`，提交 `b7c23bd`）

### 流水线参数，未经源码证明不改动

- runner 固定 `macos-15-intel`；不切 `macos-latest`、arm64 标签或已退役的 `macos-14`。
- XcodeGen 继续从官方 release 下载通用二进制，不走 Homebrew；避免 Intel runner 上源码编译 XcodeGen 占用时间或失败。
- 归档命令保持 Release 配置、无签名：`CODE_SIGNING_ALLOWED=NO`、`CODE_SIGNING_REQUIRED=NO`、`CODE_SIGNING_IDENTITY=""`；不接入描述文件或导出归档步骤。
- `actions/checkout@v4`、`actions/upload-artifact@v4` 的 Node 20 弃用提示属于动作运行环境警告，不参与 Swift 编译；未证明出包受影响前不升级动作版本。

### 工程配置，新增功能前先对照成功基线

- `project.yml` 保持最低 iOS `16.0`、`SWIFT_VERSION: "5.0"`、Bundle ID `com.localaiapp.LocalAIApp`；源码目录为 `App`、`Sources`，资源目录为 `Resources/Assets.xcassets`、`Localizable`。
- 下一批次提交前先确认 `.github/workflows/build-ipa.yml` 与 `project.yml` 相对成功基线没有漂移；若功能不需要构建参数变化，禁止顺手修改 runner、签名、XcodeGen、资源路径或 Swift 版本。

### 源码编译防护规则

- Swift 5.0 保守写法：不用 5.7+ 可选绑定简写；列表遍历使用 Identifiable 结构体；后台闭包访问实例成员显式写 `self.`；路径使用 `URL`。
- `Data.write` 只使用 `options:`；字符串写文件才使用 `String.write(to:atomically:encoding:)`。
- 同一 `struct`、`class`、`enum`、`protocol` 只能在一个文件定义；新增类型后检查重复定义。
- 类初始化器内先把 UserDefaults 读取结果存入局部常量，再赋值 `@Published` 属性和静态状态；不在全部存储属性初始化前读取 `self.属性`，也不能调用依赖 `self` 的实例方法；纯校验辅助函数改为 `static`。
- Core ML 枚举分支必须对照 Apple 当前 SDK 文档；当前可用标量/结构类型为 `string`、`int64`、`double`、`multiArray`、`dictionary`、`image`、`sequence`、`state`、`invalid`，并保留 `@unknown default`；不猜测 `bool` 等不存在成员。
- 提交前完成本地静态检查：本地化键枚举与中英文字典一致、括号平衡、类型无重复、无 Swift 5.7 简写；真实编译结果仍以 macOS Actions 的 Build and Archive 日志为准。

## 2026-12-13 第一百四十四批：补齐模板子工程 Info.plist 包元信息

- 模板生成工程缺少首页或 App 入口时，继续补入最小 SwiftUI 骨架；本轮新增 `Resources/Info.plist` 默认文件，并在生成的 XcodeGen 配置中通过 `INFOPLIST_FILE` 指向该文件。
- Info.plist 使用 `$(PRODUCT_BUNDLE_IDENTIFIER)`、`$(EXECUTABLE_NAME)` 等工程变量，不硬编码可执行文件名；包类型为 `APPL`，包含启动屏空字典和版本号占位。
- 本次只改动模板生成器的字符串文件清单；主工程 `project.yml`、工作流 runner、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 后续模板工程仍未生成完整 `.xcodeproj`、资源引用或可在本机直接打开的独立 Xcode 工程；这些属于下一批次待验证项。

## 2026-12-13 第一百四十五批：浏览器导航走加速映射并转义页面选择器

- 模型下发的打开 / 导航动作改走 `navigate(to:)`，GitHub 加速域名映射继续生效；不再绕过控制器直接写入原始 URL。
- 点击和表单提交选择器先转义反斜杠、单双引号与换行，生成 JS 字符串字面量后再交给 `querySelector`，避免选择器内特殊字符破坏页面脚本。
- 本次只改动浏览器控制器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 点击和表单提交现在通过页面脚本返回元素是否存在；异步结果回写对应动作记录，缺失元素会标记无效并说明未生效。
- 本次只改动浏览器控制器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 模板生成路径补充绝对路径、反斜杠、当前目录和上级目录跳转拦截；目标名数字开头补下划线；生成文件语言标识为空时纳入校验问题。
- 本次只改动模板管理器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 待提交仓库改动记录同样拦截不安全相对路径：禁止绝对路径、反斜杠、当前目录和上级目录跳转。
- 本次只改动仓库改动记录管理器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 下载任务只接受 http/https 地址；保存目录拦截不安全相对路径；文件名去掉斜杠和反斜杠，空名回退到地址末段或备用文件名。
- 本次只改动下载管理器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 对话附件先校验可解析扩展名；同一路径附件重复登记时跳过，避免无效文本进入模型上下文。
- 本次只改动对话状态管理器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 请求上下文限制值先归一化为非负数；空附件文本不进入提示词；脚本导入只接受 `.js` 文件。
- 运行 184、185 均为同分支新推送导致旧排队任务被自动取消，不是 Swift 编译或 xcodebuild 失败；取消运行不计入代码失败结论。
- 本次只改动请求组装与脚本管理器；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 后续同类纯逻辑修复合并为一次提交、一次构建；复杂 Core ML、网络提交和 UI 改动仍单独成批验证。
- 设置页下载目录只保留安全相对路径，非法目录回退 `Downloads`；浏览器链接清单按 href 去重，避免同一链接重复进入模型上下文。
- 文件清单只纳入常规文件；导入文件名为空时补备用名；浏览器导航只接受 `http` / `https` 地址。
- 工作流并发组已改为同分支新推送不取消旧运行；后续连续推送会排队保留各自提交 SHA 的构建，避免旧作业被取消后误判为编译失败。各 runner 使用独立工作区，不共享本地文件；缓存键保持同一分支，命中后不重复保存。
- 本次待提交改动涉及设置存储、浏览器链接、文件清单和目录工具；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 第一百五十三批运行 189：初始化器实例方法问题修复后，Build 作业成功；后续提交前先确认运行已结束，避免新推送取消旧作业。
- 第一百五十四批待提交：体积与字符数负数归零；代码编辑器空文件名、空语言标识回退；附件字节数、媒体素材序号、时长与字节数、生成文件语言标识、下载进度、速度和任务字节数统一做非负兜底。
- 本次待提交改动只涉及纯逻辑状态归一化；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 流水线提速复核：运行 191 归档编译 54.39 秒，运行 193 归档编译 68.15 秒，运行 194 冷缓存归档编译 78.62 秒；缓存命中后运行 195 为 38.93 秒、运行 196 为 49.99 秒、运行 197 为 69.07 秒。运行 192 改普通 `xcodebuild build` 后实测 94.04 秒，未快于归档方案，因此回退 `archive`，只保留固定 `build/DerivedData` 路径。运行 194 缓存未命中并保存 26.2 MB DerivedData；后续连续命中，缓存恢复约 2～3 秒。Intel runner 负载波动较大，缓存有复用收益但不能保证每次都大幅下降。缓存只复用编译中间产物，不改变源码、签名、Release 配置、Swift 版本或 dSYM 格式；缓存未命中时自动回退干净构建。

## 2026-12-13 第一百六十三批：下载记录归一化与链接主机名校验

- 下载任务旧持久化记录加载后先经过 `sanitized()` 兜底：进度限制在 0～1，速度和字节数不为负数，文本字段去除首尾空白；避免 JSON 解码绕过初始化器后保留异常数值。
- 浏览器导航、浏览器动作记录和下载入队统一要求 `http` / `https` 且主机名非空；缺少主机名的地址不进入 WebView，也不登记为有效下载或导航动作。
- 本轮只改下载管理器与浏览器控制器；流水线、缓存键、签名、Release 配置、Swift 5.0、最低 iOS 版本和 dSYM 格式保持基线不变。

## 2026-12-13 第一百六十四批：模型请求空白上下文过滤

- 浏览器上下文、下载状态上下文、生成工程上下文、历史消息正文和附件文本先去除首尾空白；纯空白内容不再进入组装提示词，附件预览也使用修剪后的文本。
- 本轮只改 `ModelRequest` 的上下文组装逻辑；消息、附件和模型记录的持久化结构、流水线、缓存键、签名、Release 配置、Swift 5.0、最低 iOS 版本和 dSYM 格式保持基线不变。

## 2026-12-13 第一百六十五批：浏览器翻译、顶部布局与 App 图标修复

- Actions 运行 `49014758044`（#201，提交 `389bd7d`）成功；缓存恢复 1.67 秒，Build and Archive 37.65 秒。
- 翻译按钮根因：旧脚本只把原始文本保存到 `dataset.originalText`，没有把页面文本替换成中文，因此页面外观不变；本轮采集去重后的文本节点，通过 `translate.googleapis.com` 的免 Key 接口翻译后回写，关闭翻译或切换页面时恢复原始文本；翻译请求带序号归属，迟到结果不会回写新页面；接口不可达时保留原文，不破坏页面操作。
- 顶部布局根因：导航按钮、地址框和翻译按钮挤在同一行，长标题使用大标题样式；本轮拆为导航行与地址行，导航按钮固定尺寸，并把浏览器导航标题改为 inline，避免窄屏横向挤压。对话页输入区同样拆为输入/发送行与辅助按钮行；模型、设置主页面标题同步改为 inline。
- 白色图标根因：`AppIcon.appiconset/Contents.json` 的 `images` 为空；本轮补入 1024×1024 PNG，并在 `project.yml` 设置 `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`。
- 本地检查：39 个 Swift 文件括号平衡、类型无重复、未发现 Swift 5.7+ 简写；JSON 与 YAML 解析通过。翻译结果在真机上还受网络对翻译接口的可达性影响，真实运行状态以 macOS Actions 编译结论和设备实测为准。

## 2026-12-13 第一百六十六批：自定义动画底部标签栏

- Actions 运行 `49015557295`（#202，提交 `849914e`）成功；缓存恢复 6.58 秒，Build and Archive 59.84 秒。
- 原 `TabView` 标签栏改为自定义胶囊按钮组；选中高亮块通过 `matchedGeometryEffect` 在 Tab 间滑动，切换使用弹簧动画，选中图标同步轻微缩放。
- 对话、浏览器、模型/模板、设置四个入口保持不变；底部图标只替换视觉样式，不改变各自页面的环境对象注入。
- 本地检查：括号平衡、类型无重复、未发现 Swift 5.7+ 简写；真实界面动效仍需在设备上复核，编译结果以 macOS Actions 为准。

## 2026-12-13 第一百六十七批：IPA 工件去除外层压缩包

- Actions 运行 `49016128779`（#204，提交 `c4c4e65`）成功；缓存恢复 3.63 秒，Build and Archive 47.45 秒，IPA 工件上传 2.41 秒。
- 旧 `actions/upload-artifact@v4` 对单文件也会再打一层 zip，浏览器下载后需要先解压；本轮改用 `upload-artifact@v7` 并设置 `archive: false`，只上传单个 `LocalAIApp.ipa`，下载文件直接保留 `.ipa` 后缀。
- IPA 格式本身仍是 iOS 标准的归档容器；这里去掉的是 Actions 工件额外套的外层 zip，不改变 `.app`、签名基线、Release 配置或未签名产物结构。
- 预防规则：单文件免压缩上传必须使用支持 `archive` 参数的 v7；`path` 只能匹配一个文件，不能继续用目录或通配符上传多个工件。

## 2026-12-13 第一百六十八批：标签栏弹簧动画与对话底部外观对齐

- Actions 运行 `49016774307`（#206，提交 `ea4f5bc`）成功；缓存恢复 3.54 秒，Build and Archive 52.29 秒，IPA 工件上传 2.06 秒。台账-only 运行 `49016302137`（#205，提交 `156e2f1`）同样成功。
- 标签栏选中高亮块继续使用 `matchedGeometryEffect` 在四个 Tab 间滑动；四个按钮均分宽度，高亮胶囊在槽位内留 6 点内边距；弹簧响应 0.28、阻尼 0.75；设置页开启“减弱动效”时动画返回 `nil`，直接切换状态，不锁界面。
- 对话页移除独立麦克风按钮，不再让语音图标浮在标签栏外侧；“按住说话”条只负责外观展示与键盘输入态切换；App 不自带录音引擎，也不接入外部语音识别，不能把该展示态描述成真实语音输入。
- 预防规则：最低 iOS 16 只使用该版本可用的 SF Symbol；标签栏动画必须读取 `settings.reduceMotion`；四个 Tab 的页面归属、环境对象注入和导航关系保持不变。

## 2026-12-13 第一百七十批：浏览器工具栏、主题背景与翻译入口整理

- Actions 运行 `49017087003`（#207，提交 `d76693e`）成功；缓存恢复 2.90 秒，Build and Archive 44.63 秒，IPA 工件上传 2.06 秒。Actions 运行 `49017623678`（#208，提交 `e3cc3d1`）成功；缓存恢复 3.45 秒，Build and Archive 65.62 秒，IPA 工件上传 2.21 秒。
- 浏览器 Tab 隐藏 SwiftUI 系统导航栏，后退、前进、刷新、停止和链接入口留在浏览器自有工具栏并贴到顶部；地址栏内的翻译入口改为小地球图标，不再使用宽幅文字按钮。
- 页面导航完成后复位翻译请求序号与译文映射；翻译结果为空或网络失败时回收选中态，避免图标仍显示已翻译。WKWebView 背景、滚动视图背景和页面底色统一使用动态 `systemBackground`，跟随浅色/深色主题。
- 地址输入框继续使用原生 TextField，保留长按后的粘贴、剪切、复制、全选等系统编辑菜单；不要用自定义 contextMenu 替换原生文本编辑菜单。
- 预防规则：翻译异步结果必须用请求序号归属当前页面；WebView 背景使用动态 UIColor；浏览器自有工具栏替代系统导航栏时，链接等原有入口要一并移入浏览器工具栏，不能留在被隐藏的系统导航栏里。翻译接口在真机网络下的可达性仍需设备实测。

## 2026-12-13 第一百七十一批：设置页开关说明与排版

- Actions 运行 `49017842660`（#209，提交 `1437a85`）成功；缓存恢复 4.37 秒，Build and Archive 86.50 秒，IPA 工件上传 2.22 秒。
- 每个开关补充分行副标题：标题使用 subheadline，说明使用 caption 次级文字；语言与主题选择项同样补充用途说明。
- 设置行使用左侧标题/说明、右侧开关的标准分组列表结构；不把说明文字堆进开关标题，避免标题过长或字号混乱。
- 预防规则：新增设置文案必须同时补 `LocalizedKey` 枚举、中文表和英文表；开关说明只描述当前已接通行为，预留功能需明确标注为预留。

## 2026-12-13 第一百七十二批：AppIcon 资源未进入 IPA 修复

- Actions 运行 `49018132402`（#210，提交 `c727bc1`，台账-only）成功；缓存恢复 3.34 秒，Build and Archive 53.90 秒，IPA 工件上传 1.56 秒。
- Actions 运行 `49018409568`（#211，提交 `22177ba`）成功；缓存恢复 6.15 秒，Build and Archive 97.50 秒，IPA 工件上传 3.35 秒。IPA 复核已包含 `Assets.car`、`AppIcon60x60@2x.png`、`AppIcon76x76@2x~ipad.png` 和中英文 `Localizable.strings`。
- 检查 #209 IPA：`.app` 内只有 `Info.plist`、可执行文件和 `PkgInfo`，不存在 `Assets.car`、AppIcon 图片或 `Localizable.strings`。根因是 `project.yml` 顶层 `resources:` 不是 XcodeGen Target 支持的键；XcodeGen 只解析 `sources:`，资源目录被忽略，iOS 找不到图标后回退为白色占位图标。
- 修复：把 `Resources/Assets.xcassets` 与 `Localizable` 移入 `sources:`，并显式标记 `buildPhase: resources`；AppIcon 替换为 1024×1024 深蓝渐变、白色 AI 对话气泡与星芒图标。
- 预防规则：改动工程资源后，必须下载 IPA 解压核对 `.app` 内存在 `Assets.car` 和本地化 strings；编译成功不等于资源已经打包进 Bundle。

## 2026-12-13 第一百七十三批：浏览器底部工具栏与设置排版

- Actions 运行 `49020070370`（#213，提交 `54b15d7`）成功；IPA 内已复核 `Assets.car`、AppIcon 图片、中英文 `Localizable.strings` 与 `CFBundleIconName = AppIcon`。
- 浏览器后退、前进、刷新、书签、历史、翻译、脚本入口移到底部 Dock 上方的独立工具栏；历史与书签使用持久化条目，可点击重新打开并滑动删除。
- 浏览器增加独立主题切换（跟随系统/浅色/深色），页面完成加载后注入覆盖样式；进度条读取 `WKWebView.estimatedProgress`。
- 设置页语言与外观改为纵向单选行；开关行加高、标题/说明间距放宽；定位开关切换时才申请系统定位授权；已删除无效的减弱动效开关及其本地化键。
- 预防规则：底部 Dock 会遮挡最后一节设置，设置列表必须预留底部安全间距；Web 页面背景只能由注入 CSS 覆盖网页自身样式，WebView 容器背景不等于网页背景。

## 2026-12-13 第一百七十四批：设置点击与浏览器翻译覆盖

- 设置页语言、外观行改用 `contentShape(Rectangle()) + onTapGesture`，44 点触控高度；避免 `Form` 内 `Button(.plain)` 标签区域点击不触发的问题。
- 浏览器翻译从固定标签元素改为 `TreeWalker` 遍历全部文本节点，覆盖链接可见文字、按钮文字、`placeholder`、`title` 与 `aria-label`；`href` 保持原文不翻译，避免破坏导航。
- 浏览器底部工具栏按钮改为等宽排布，图标 18pt、触控高度 40pt；翻译进行中显示进度态并禁用重复触发。
- VM 无 Swift/Xcode，本轮仅完成括号、类型边界、Swift 5.0 写法和本地化键一致性静态检查；真实编译以 macOS Actions 结论为准。

## 2026-12-13 第一百七十五批：对话语音胶囊与附件按钮

- “按住说话”改为 44 点高的紧凑胶囊；长按进入按压态，松开后恢复文本输入并聚焦输入框，唤起当前系统键盘。
- 胶囊右侧保留圆形键盘切换按钮；圆形加号按钮打开文件/图片附件选择器。
- 平台边界：宿主 App 无法通过公开 API 直接点击第三方输入法扩展内部的麦克风按钮；语音识别若接入，只能由本机 App 单独申请麦克风与语音识别权限后实现。
- VM 无 Swift/Xcode，本轮仅完成静态检查；真实编译以 macOS Actions 结论为准。

## 2026-12-13 第一百五十二批运行 188 编译失败修复

- 运行编号：`49009906051`，提交 `b185425`，Build and Archive 退出码 65；作业结论为 `failure`，不是并发取消。
- 失败阶段：Swift 编译 `Sources/Settings/SettingsStore.swift`。
- 根因：初始化器在全部存储属性初始化完成前调用实例方法 `safeDirectory`，Swift 报 `self` 已在方法调用中使用；实例方法首参携带 `self`，初始化阶段不可用。
- 修复方式：目录校验辅助函数改为 `private static func`，初始化器通过 `SettingsStore.safeDirectory(_:)` 调用；下载管理器未再修改的局部变量由 `var` 改为 `let`，消除编译警告。
- 预防规则：初始化器内的纯字符串、路径校验只使用局部常量、顶层或静态方法；新增此类辅助函数时直接标 `static`，避免把实例方法填入 `init`。
- 仍未接通完整 Xcode 工程文件生成、真实 GitHub 网络提交与鉴权、真实翻译引擎、表单字段填写和网页内容深度识别；这些属于后续待验证项。

## 2026-12-13 第一百七十六批：历史会话、模型模板条件与对话设置排版

- Actions 运行 `49021633912`（#216，提交 `6da2f38`）成功；Actions 运行 `49022181754`（#217，提交 `f867eb3`）成功。
- `ChatStore` 新增历史会话归档：当前会话非空时存入 `ChatSession` 列表，可恢复消息与附件，也可滑动删除；对话页左上角为历史会话入口，右上角为新对话入口。
- 模型行增加文件存在性与启用状态判断；停用或文件缺失时禁用加载。模板拼装前检查占位符完整性，缺参数时禁用拼装按钮并显示缺失数量。
- 对话气泡、输入胶囊与设置行按参考截图调整视觉层级；设置行左侧增加蓝色圆形图标容器。
- 平台边界：现有 `ModelManager` 只预留已映射字符串输入/输出的 Core ML prediction；Swift Transformers 风格的有状态 LLM `.mlpackage` 还需要接入分词器、状态缓存和输出后处理，不能直接当作普通字符串模型导入。

## 2026-12-13 第一百七十七批：统一分组卡片与列表行排版

- Actions 运行 `49022523893`（#218，提交 `5d5282c`，台账-only）成功；Actions 运行 `49023077555`（#219，提交 `85be38f`）成功。
- 新增 `AppRowStyle.swift` 统一蓝色圆形图标、标题/副标题、右侧状态与箭头；设置、模型/模板、历史会话、浏览历史、书签和脚本清单复用同一行样式。
- 根视图、对话页和浏览器页使用顶部近黑到底部深蓝渐变；列表与表单隐藏系统背景，行背景使用分组卡片色。
- 预防规则：新增列表行必须先复用通用行组件；动作按钮放在 trailing 区域，标题与副标题占用左侧固定层级；不要为单个页面另写一套圆形图标或卡片背景。
- VM 无 Swift/Xcode，本轮仅完成括号平衡、类型重复、Swift 5.0 写法、本地化键和 YAML 静态检查；真机视觉间距仍需设备复核。

## 2026-12-13 第一百七十八至一百八十批：镜像管理、语言保留标签、模型模板排版

- Actions 运行 `49024176220`（#221，提交 `68acf18`）成功；Actions 运行 `49024266500`（#222，提交 `42d7369`）成功；Actions 运行 `49024413256`（#223，提交 `c0c76dd`）成功。
- 下载镜像条目在设置内增删改、启停与复制；下载器和浏览器导航在入队或导航时解析启用镜像前缀，原始来源 URL 仍保留在任务记录中。
- 语言切换重建根视图时，当前标签改为外层 `@State` Binding 传入，避免重建后被重置到对话页。
- 模型、模板、下载、媒体和文件清单统一复用分组卡片与 `AppRowView`，动作按钮移到标题/副标题下方的操作行。
- 预防规则：镜像域名属于外部可用性资源，不能在代码中承诺必然可达；语言切换不得通过根视图 `@State` 保存标签；列表动作按钮不得挤压主标题宽度。

## 2026-12-13 第一百八十一批：对话输入栏避让 Dock 与 CI 版本递增

- 对话输入栏从主 `VStack` 末尾兄弟视图改为页面 `.safeAreaInset(edge: .bottom)`；底部固定 Dock 的安全区由 SwiftUI 分层预留，避免输入行被 Dock 遮挡。
- `Info.plist` 的短版本与构建号改为 `$(MARKETING_VERSION)`、`$(CURRENT_PROJECT_VERSION)`；`project.yml` 提供本地默认值，Actions 在归档命令中覆盖当前版本。
- `VERSION` 文件保存上一次发布版本；流水线每次构建先递增补丁号，IPA 工件名带 `v主.次.补丁` 标签；版本文件在构建成功后提交回仓库，提交信息带 `[skip ci]`，避免版本提交再次触发流水线造成循环构建。
- 预防规则：底部常驻输入条必须使用 `safeAreaInset`，不要放在被 Dock 覆盖的普通 `VStack` 末尾；CI 覆盖版本号时必须同时处理 Info.plist 变量、工程默认值、归档命令参数和工件名称。
- VM 无 Swift/Xcode，本轮仅完成 YAML、plist、括号平衡与 Swift 5.0 写法静态检查；真实编译结论以 macOS Actions 的 Build and Archive 日志为准。

## 2026-12-13 第一百八十二批：模型模板页背景跟随全局主题

- Actions 运行 `49025397581`（#225，提交 `de3a353`）成功；本次构建版本 `v0.0.2`。
- 模型/模板页原先只隐藏 List 滚动背景，没有挂载 `AppPalette.pageGradient(for:)`，页面会露出默认列表底色，与对话、浏览器、设置页的深浅渐变不一致。
- 修复为在 List 后读取 `colorScheme`，并复用全局深浅渐变背景；行背景、标题色和副标题色继续使用 `AppPalette` 动态令牌，不写死深色或浅色。
- 预防规则：新增 List/Form 页面时必须同时处理 `scrollContentBackground(.hidden)` 与全局页面渐变背景；主题统一先查背景容器，再查卡片和文字令牌。

## 2026-12-13 第一百八十三批：接入 Core ML LLM 本地推理链路

- 本轮接入 Swift Transformers 的 `LanguageModel` 包装层：先按 `inputIds`/`logits` 描述识别自回归语言模型，再从同模型旁的本地分词器目录读取 `tokenizer.json` 与 `tokenizer_config.json`，避免首次推理联网回 Hugging Face；生成阶段由库内部完成分词、KV 状态缓存和逐 token 解码。
- 工程新增 `swift-transformers` SPM 依赖；LLM 类型与调用全部放在 iOS 18.0 可用性守卫内，普通图像/分类 Core ML 模型继续走原标量预测兜底路径。
- 模型扫描扩展到 `.mlpackage`；目录模型文件体积按递归文件大小统计；`.mlmodel`/`.mlpackage` 先经 `MLModel.compileModel` 编译后再载入。
- 预防规则：SPM 依赖必须在 `project.yml` 的 `packages` 与目标 `dependencies` 分别声明，`sources` 资源路径不得误放进 `dependencies`；可用性不可用类型的属性、包装方法和调用点都要由 `if #available(iOS 18.0, *)` 包住；本地 LLM 必须同时具备模型权重和配套分词器，缺少分词器不得降级为联网下载。
- Actions 运行 `49026495733`（#227，提交 `275febe5`）失败，Build and Archive 退出码 65；失败阶段为 Swift 编译 `Sources/Models/ModelManager.swift:76`。
- 根因：Swift 不允许给存储属性直接标记 `@available(iOS 18.0, *)`，而 `LanguageModel` 本身是 iOS 18.0 可用类型；直接写成可选存储属性会触发 `stored properties cannot be marked potentially unavailable with '@available'`。
- 修复：LLM 实例改由 `AnyObject?` 类型擦除容器持有，只在 iOS 18.0 可用性守卫内强转回 `LanguageModel`；分词器目录要求同时存在 `tokenizer.json` 与 `tokenizer_config.json`；输出 token 按 iPhone 13 Pro Max（A15、6GB 内存）限定在 64–256，控制 KV 缓存与常驻内存。
- 预防规则：高版本专有类不能作为低版本部署目标的直接存储属性类型；需要类型擦除容器或可选包装，强转和使用仍留在可用性分支内；本地分词器配置缺失要在加载前拦截，不能等到生成阶段才报错。
- Actions 运行 `49027542606`（#228，提交 `dfb5755`）成功；Build and Archive、IPA 打包与工件上传均完成，版本 `v0.0.4`，IPA 工件 `LocalAIApp-v0.0.4.ipa`。
- 编译成功只证明 Swift/SPM/归档链路通过；真机对话仍需导入版本匹配的 Core ML 模型目录与本地分词器目录，模型权重适配、聊天模板、流式取消与防重复提交尚未在设备上验证。
- Actions 运行 `49028289505`（#229，提交 `9bd9fdd`）成功；版本 `v0.0.5`，IPA 工件 `LocalAIApp-v0.0.5.ipa`。
- 模型/模板页 List 原先没有底部预留间距，最后一项会被自定义底部 Dock 遮挡；对齐设置页补充 88pt 底部间距，使滚动内容可以停在 Dock 上方。
- 预防规则：主界面所有 List/ScrollView 都要按底部固定 Dock 预留安全间距；新增页面不能只检查首屏可见性，必须滚动到最后一节确认末行和操作按钮不被 Dock 覆盖。
- VM 无 Swift/Xcode，提交前只完成 YAML、空白、路径与 Swift 5.0 保守写法静态检查；本次布局修复的真机间距待设备复核。

## 2026-12-13 第一百八十六批：浏览器网页直连、性能清理与对话输入栏可见性

- 浏览器网页导航不再套用 GitHub 下载镜像；镜像前缀只保留给下载管理器处理文件下载，避免 Web 会话被 404/403 或超时的下载代理切断。
- WKWebView 使用默认持久数据存储并显式启用 JavaScript；用户脚本重新应用前先清空旧脚本，主题样式仅在浅色/深色状态变化时注入一次，减少重复 JS 注入造成的卡顿。
- 导航失败补充 `didFail` 与 `didFailProvisionalNavigation` 回调，页面错误在地址栏下方展示；取消导航的 `NSURLErrorCancelled` 不作为错误提示。
- 对话输入栏从嵌套在页面内的 `safeAreaInset` 移回主 `VStack` 末尾普通兄弟视图；外层 Dock 已通过根视图 `safeAreaInset` 预留底部安全区，输入栏在 Dock 上方排布。输入按钮补 `contentShape(Rectangle())`，发送按钮在空文本或回复中禁用，避免不可点和重复提交。
- Actions 运行 `49030409479` 结论为 failure；Build and Archive、IPA 打包和工件上传均已完成，失败只发生在最后的 Persist Version Bump 推送：构建期间 main 出现新提交，版本号提交直接 `git push` 被拒绝。根因不是 Swift 编译、归档或签名问题。
- 预防规则：下载镜像与网页浏览器会话必须分开；底部常驻控件先确认外层 Dock 是否已预留安全区，再决定使用嵌套 `safeAreaInset` 或普通 VStack 兄弟节点；按钮触控区域要显式给 `contentShape`；版本号改动必须先提交成本地提交，再执行 `git pull --rebase origin main`，最后推送，不能在脏工作树上先变基。

## 2026-12-13 第一百八十七批：PS4 局域网 OpenAI 兼容模型接入

- 模型/模板页新增局域网模型分区：服务地址、访问密钥、模型名称、启用开关与测试连接；配置持久化到本机 UserDefaults，访问密钥不写入源码、台账或提交信息。
- `RemoteModelStore` 走 OpenAI 兼容 `chat/completions` 接口，请求头带 `Bearer` 密钥；远程模型启用且配置完整时，`ModelManager.replyStream` 优先调用远程接口，整段回复进入现有代码块与浏览器动作解析路径，失败沿用现有错误提示。
- `Info.plist` 仅补充 `NSAllowsLocalNetworking` 放行局域网 HTTP，不放开全局任意加载；远程服务必须与手机处于同一 Wi-Fi 网段。
- 边界：PS4 主机实际模型名称、返回字段和是否支持流式输出需在同一局域网真机复核；当前远程对话为非流式整段返回，未接入历史消息角色数组，也未实现远程请求取消。
- Actions 运行 `49031181426`（提交 `ef7d168`，版本 `v0.0.7`）成功；Build and Archive、IPA 打包和工件上传完成，产物 `LocalAIApp-v0.0.7.ipa`。日志仅有既有 WKWebView `javaScriptEnabled` 废弃警告和方向提示，无 Swift 编译错误。
- 预防规则：新增局域网 HTTP 例外必须保持窄范围；新 UI 文案同步补齐 `LocalizedKey`、中文表和英文表；外部接口凭据不能硬编码进仓库。
- VM 无 Swift/Xcode，提交前仅完成源码引用、本地化键、plist 与 Swift 5.0 保守写法静态检查；远程接口的真机可达性、模型名称和返回字段仍需手机与 PS4 处于同一 Wi-Fi 后实测。

## 2026-12-13 第一百八十八批：版本号收尾步骤变基顺序修复

- Actions 运行 `49030409479` 的 Build and Archive、IPA 打包与工件上传已完成；失败仅在收尾推送，原因是构建期间 main 出现新提交，未变基的本地版本号提交直接推送被拒绝。
- Actions 运行 `49032347747` 的 Build and Archive、IPA 打包与工件 `LocalAIApp-v0.0.8.ipa` 已完成；`Persist Version Bump` 退出码 128，根因是工作流先执行 `git pull --rebase origin main`，此时 `Prepare Build Version` 改出的 VERSION 仍是未暂存改动，Git 拒绝在脏工作树上变基。
- 修复顺序调整为：先 `git add VERSION` 并提交版本号提交，再 `git pull --rebase origin main` 合并远端新提交，最后 `git push`。
- 预防规则：本地版本号提交必须先成为干净提交；变基只能作用于已提交内容，不能在存在未暂存或未提交改动的工作树上直接执行。
