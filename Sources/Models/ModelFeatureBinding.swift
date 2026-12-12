import Foundation

// Core ML 输入 / 输出特征映射预留记录：真实模型接入时，按模型特征名称、类型和映射状态登记。
struct MLFeatureBinding: Identifiable {
    let id: UUID
    var featureName: String
    var featureType: String
    var isMapped: Bool
    var mappingNote: String

    init(
        id: UUID = UUID(),
        featureName: String,
        featureType: String,
        isMapped: Bool,
        mappingNote: String
    ) {
        self.id = id
        self.featureName = featureName
        self.featureType = featureType
        self.isMapped = isMapped
        self.mappingNote = mappingNote
    }

    // 特征名称字符数；供模型适配状态与上下文占用估算。
    var featureNameCharacterCount: Int {
        return featureName.count
    }

    // 特征类型字符数；供模型适配状态与上下文占用估算。
    var featureTypeCharacterCount: Int {
        return featureType.count
    }

    // 映射备注字符数；供模型适配排查上下文占用估算。
    var mappingNoteCharacterCount: Int {
        return mappingNote.count
    }
}
