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
        self.byteCount = byteCount
        self.orderIndex = orderIndex
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
    }
}

// 本地媒体目录：合成图片、剪辑成片与临时素材统一归类存放。
enum MediaDirectories {
    static var images: URL {
        AppDirectories.folder("Media/Images")
    }

    static var videos: URL {
        AppDirectories.folder("Media/Videos")
    }

    static var exports: URL {
        AppDirectories.folder("Media/Exports")
    }
}
