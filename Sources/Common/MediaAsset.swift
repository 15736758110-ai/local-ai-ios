import Foundation

// 媒体素材条目：图片合成与视频剪辑模块共用。第一版只做素材登记、排序与导出路径预留；
// 不接入 AI 图像生成或视频生成模型。
struct MediaAsset: Identifiable, Codable {
    let id: UUID
    var fileName: String
    var assetType: AssetType
    var localPath: String
    var byteCount: Int64
    var orderIndex: Int
    var durationSeconds: Double
    var createdAt: Date

    enum AssetType: String, Codable {
        case image
        case video
        case audio
    }

    init(id: UUID = UUID(), fileName: String, assetType: AssetType, localPath: String, byteCount: Int64, orderIndex: Int, durationSeconds: Double = 0, createdAt: Date = Date()) {
        self.id = id
        self.fileName = fileName
        self.assetType = assetType
        self.localPath = localPath
        self.byteCount = max(0, byteCount)
        self.orderIndex = max(0, orderIndex)
        self.durationSeconds = max(0, durationSeconds)
        self.createdAt = createdAt
    }

    // 时长展示文本；无时长素材返回空字符串。
    var durationText: String {
        guard durationSeconds > 0 else {
            return ""
        }
        let seconds = Int(durationSeconds.rounded())
        let minutes = seconds / 60
        let rest = seconds % 60
        return String(format: "%02d:%02d", minutes, rest)
    }

    // 素材文件名字符数；供媒体清单占用与状态排查估算。
    var fileNameCharacterCount: Int {
        return fileName.count
    }

    // 素材本机路径字符数；供媒体清单上下文占用估算。
    var localPathCharacterCount: Int {
        return localPath.count
    }

    // 素材类型标识字符数；供媒体清单元信息占用估算。
    var assetTypeRawValueCharacterCount: Int {
        return assetType.rawValue.count
    }

    // 媒体素材清单总字节数；供本地素材目录存储占用汇总展示。
    static func totalByteCount(in assets: [MediaAsset]) -> Int64 {
        var total: Int64 = 0
        for asset in assets {
            total += max(0, asset.byteCount)
        }
        return total
    }
}

// 本地媒体目录：合成图片、剪辑成片与临时素材统一归类存放。
enum MediaDirectories {
    // 固定媒体文件夹数量；供目录状态展示与存储排查使用。
    static var mediaFolderCount: Int {
        return 3
    }

    static var images: URL {
        AppDirectories.folder("Media/Images")
    }

    static var videos: URL {
        AppDirectories.folder("Media/Videos")
    }

    static var exports: URL {
        AppDirectories.folder("Media/Exports")
    }

    static func directory(for type: MediaAsset.AssetType) -> URL {
        switch type {
        case .image: return images
        case .video: return videos
        case .audio: return AppDirectories.folder("Media/Audio")
        }
    }
}
