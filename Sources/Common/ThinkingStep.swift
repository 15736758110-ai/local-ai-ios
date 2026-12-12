import Foundation

// 模型自动思考步骤：先分析需求、规划步骤，再决定是否联网、开网页、调模板、写代码；
// 思考步骤与最终回答分开渲染。第一版预留步骤展示接口，步骤由本地编排生成。
struct ThinkingStep: Identifiable, Codable {
    let id: UUID
    var title: String
    var detail: String
    var status: StepStatus
    var createdAt: Date

    enum StepStatus: String, Codable {
        case pending
        case running
        case completed
        case failed
    }

    init(id: UUID = UUID(), title: String, detail: String, status: StepStatus, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.detail = detail
        self.status = status
        self.createdAt = createdAt
    }

    // 思考步骤详情字符数；供思考进度与上下文占用估算。
    var detailCharacterCount: Int {
        return detail.count
    }

    // 思考步骤标题字符数；供思考进度元信息占用估算。
    var titleCharacterCount: Int {
        return title.count
    }
}

// 信息不足时的确认弹窗：歧义选项、参数追问、条目选择、动作确认四类；
// 用户选择后接续自动流程。第一版先实现固定选项框。
struct ConfirmationPrompt: Identifiable, Codable {
    let id: UUID
    var question: String
    var options: [PromptOption]
    var promptKind: PromptKind

    enum PromptKind: String, Codable {
        case ambiguity       // 需求有歧义，需要选择方向
        case parameter       // 缺少参数，需要补充
        case selection       // 多条目选择
        case confirmation    // 关键动作二次确认
    }

    init(id: UUID = UUID(), question: String, options: [PromptOption], promptKind: PromptKind) {
        self.id = id
        self.question = question
        self.options = options
        self.promptKind = promptKind
    }

    // 已选选项值：确认弹窗接续流程时读取；未选择返回空字符串。
    var selectedValue: String {
        guard let preferred = options.first(where: { $0.isPreferred }) else {
            return ""
        }
        return preferred.value
    }

    // 弹窗选项数量；供确认弹窗界面与上下文占用估算。
    var optionCount: Int {
        return options.count
    }

    // 弹窗问题字符数；供确认弹窗上下文占用估算。
    var questionCharacterCount: Int {
        return question.count
    }
}

struct PromptOption: Identifiable, Codable {
    let id: UUID
    var label: String
    var value: String
    var isPreferred: Bool

    init(id: UUID = UUID(), label: String, value: String, isPreferred: Bool = false) {
        self.id = id
        self.label = label
        self.value = value
        self.isPreferred = isPreferred
    }

    // 选项标题字符数；供确认弹窗元信息占用估算。
    var labelCharacterCount: Int {
        return label.count
    }

    // 选项值字符数；供确认弹窗元信息占用估算。
    var valueCharacterCount: Int {
        return value.count
    }
}
