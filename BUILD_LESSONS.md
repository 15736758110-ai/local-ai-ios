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
- 工作流并发组配置为同分支新推送取消旧运行；因此连续推送产生的 `cancelled` 作业不是编译失败，也不代表 xcodebuild 报错。后续先等当前运行结束，再推送下一组改动。
- 本次待提交改动涉及设置存储、浏览器链接、文件清单和目录工具；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 第一百五十三批运行 189：初始化器实例方法问题修复后，Build 作业成功；后续提交前先确认运行已结束，避免新推送取消旧作业。
- 第一百五十四批待提交：体积与字符数负数归零；代码编辑器空文件名、空语言标识回退；附件字节数、媒体素材序号、时长与字节数、生成文件语言标识、下载进度、速度和任务字节数统一做非负兜底。
- 本次待提交改动只涉及纯逻辑状态归一化；工作流、`project.yml`、签名、XcodeGen、Swift 版本和最低 iOS 版本保持成功基线不变。
- 流水线提速复核：运行 191 成功，Build 阶段 54.39 秒，对比运行 187 的 65.22 秒；目标设备匹配警告已消失。下一批去掉 `archive` 包装，改用普通 `xcodebuild build` 并指定固定 `build/DerivedData`，先移除归档目录处理；独立 dSYM 格式、签名、Release 配置和工程基线保持不变。若普通编译产物路径验证成功，再评估 DerivedData 增量缓存；缓存恢复与保存本身有开销，不能默认必然提速。

## 2026-12-13 第一百五十二批运行 188 编译失败修复

- 运行编号：`49009906051`，提交 `b185425`，Build and Archive 退出码 65；作业结论为 `failure`，不是并发取消。
- 失败阶段：Swift 编译 `Sources/Settings/SettingsStore.swift`。
- 根因：初始化器在全部存储属性初始化完成前调用实例方法 `safeDirectory`，Swift 报 `self` 已在方法调用中使用；实例方法首参携带 `self`，初始化阶段不可用。
- 修复方式：目录校验辅助函数改为 `private static func`，初始化器通过 `SettingsStore.safeDirectory(_:)` 调用；下载管理器未再修改的局部变量由 `var` 改为 `let`，消除编译警告。
- 预防规则：初始化器内的纯字符串、路径校验只使用局部常量、顶层或静态方法；新增此类辅助函数时直接标 `static`，避免把实例方法填入 `init`。
- 仍未接通完整 Xcode 工程文件生成、真实 GitHub 网络提交与鉴权、真实翻译引擎、表单字段填写和网页内容深度识别；这些属于后续待验证项。
