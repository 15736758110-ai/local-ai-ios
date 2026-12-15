# Local AI iOS

## 项目定位
运行于 iPhone 的本地 AI 助手。保留 Agent 任务规划与工具执行、模型流式回答、聊天记录、GGUF 文件导入管理、普通浏览器、下载器、语音交互及主题设置。

## 核心功能
- **Agent**：模型根据用户任务规划步骤，调用浏览器工具执行操作，并将执行结果交回模型继续处理。
- **流式回答**：模型生成内容逐段显示，支持停止、重新生成与回答过程状态展示。
- **模型管理**：导入、管理 GGUF 模型文件，并支持配置兼容的远程模型服务。
- **浏览器**：普通网页浏览、导航、历史记录、书签、脚本与网页翻译。
- **下载器**：后台下载、暂停、继续、取消、重试、进度展示及文件管理。
- **聊天**：本地持久化聊天记录、附件导入、语音输入与语音朗读。
- **设置**：语言、主题、模型与下载相关设置。

## 明确不包含的扩展
本项目不实现模板工程自动拼装、模型生成工程后自动提交 GitHub、IPA 自动签名与侧载分发、基于定位的新闻天气推送、定时热点推送、图片合成或视频剪辑等扩展任务。GitHub Actions 仅用于构建未签名 IPA 工件。

## 构建
项目使用 XcodeGen。首次构建需在 macOS + Xcode 环境运行：

```sh
xcodegen generate
xcodebuild -project LocalAIApp.xcodeproj -scheme LocalAIApp -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

GitHub Actions 工作流会在推送到 main 后构建并上传未签名 IPA 工件；不执行签名或侧载。
