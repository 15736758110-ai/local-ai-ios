import Foundation

enum DirectoryCopyError: Error, LocalizedError {
    case sourceMissing

    var errorDescription: String? {
        switch self {
        case .sourceMissing:
            return "所选文件或目录不存在"
        }
    }
}

// 本机应用目录：模型、脚本、模板、下载文件统一放在 Documents 下的固定子文件夹。
// 目录不存在时自动创建；文件复制、删除、体积查询在此集中处理，避免各模块重复写文件逻辑。
enum AppDirectories {
    private static let fileManager = FileManager.default

    static var documents: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    // 业务文件根目录；自定义下载子目录相对该目录拼接。
    static var root: URL {
        return documents
    }

    static var models: URL {
        folder("Models")
    }

    static var scripts: URL {
        folder("Scripts")
    }

    static var templates: URL {
        folder("Templates")
    }

    static var downloads: URL {
        folder("Downloads")
    }

    static var projects: URL {
        folder("Projects")
    }

    static var media: URL {
        folder("Media")
    }

    static var exports: URL {
        folder("Exports")
    }

    static func folder(_ name: String) -> URL {
        let url = documents.appendingPathComponent(name, isDirectory: true)
        if !fileManager.fileExists(atPath: url.path) {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    // 读取文件体积；读不到时返回 0。
    static func fileSize(of url: URL) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]) else {
            return 0
        }
        guard let size = values.fileSize else {
            return 0
        }
        return Int64(size)
    }

    // 复制文件选择器提供的外部文件。File Provider/iCloud 文件必须在安全作用域内
    // 通过 NSFileCoordinator 读取，避免文件尚未下载或协调访问时直接 copyItem 失败。
    static func copyFile(from source: URL, to folder: URL) throws -> URL {
        let accessing = source.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                source.stopAccessingSecurityScopedResource()
            }
        }

        var coordinatedURL = source
        var coordinationError: NSError?
        var copyError: Error?
        var copiedURL: URL?

        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: source,
            options: [],
            error: &coordinationError
        ) { readableURL in
            coordinatedURL = readableURL
            guard fileManager.fileExists(atPath: readableURL.path) else {
                copyError = DirectoryCopyError.sourceMissing
                return
            }

            let originalName = readableURL.lastPathComponent.isEmpty ? "imported-file" : readableURL.lastPathComponent
            var destination = folder.appendingPathComponent(originalName)
            var index = 2
            while fileManager.fileExists(atPath: destination.path) {
                let ext = readableURL.pathExtension
                let base = readableURL.deletingPathExtension().lastPathComponent
                let candidate = "\(base)-\(index)" + (ext.isEmpty ? "" : ".\(ext)")
                destination = folder.appendingPathComponent(candidate)
                index += 1
            }

            do {
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
                try fileManager.copyItem(at: readableURL, to: destination)
                copiedURL = destination
            } catch {
                copyError = error
            }
        }

        if let coordinationError {
            throw coordinationError
        }
        if let copyError {
            throw copyError
        }
        guard let copiedURL else {
            throw DirectoryCopyError.sourceMissing
        }
        return copiedURL
    }

    static func removeFile(at url: URL) {
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }

    // 固定业务文件夹数量；供目录状态与存储占用排查展示。
    static var fixedFolderCount: Int {
        return 7
    }

    // 列出文件夹内指定扩展名的文件数量；不递归子目录。
    static func fileCount(in folder: URL, extensions: [String]) -> Int {
        return files(in: folder, extensions: extensions).count
    }

    // 列出文件夹内指定扩展名的文件（不递归子目录）。
    static func files(in folder: URL, extensions: [String]) -> [URL] {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let lowered = extensions.map { $0.lowercased() }
        return contents.filter { lowered.contains($0.pathExtension.lowercased()) }
    }

    // 递归列出子目录内指定扩展名的文件；Core ML 模型包可能位于仓库目录的嵌套层级。
    static func recursiveFiles(in folder: URL, extensions: [String]) -> [URL] {
        let lowered = extensions.map { $0.lowercased() }
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var result: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            let lowerName = item.lastPathComponent.lowercased()
            let matchesExtension = lowered.contains(item.pathExtension.lowercased())
            let matchesDirectorySuffix = lowerName.hasSuffix(".mlmodelc") || lowerName.hasSuffix(".mlpackage")
            if matchesExtension || matchesDirectorySuffix {
                result.append(item)
            }
        }
        return result.sorted { $0.path < $1.path }
    }
}
