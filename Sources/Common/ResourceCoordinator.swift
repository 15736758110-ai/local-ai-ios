import Foundation
import UIKit

// 分阶段资源编排：检索阶段只保留浏览器 / 网络摘要，生成阶段释放网页页面内容；模型与 WebView 都不并发驻留大对象。
final class ResourceCoordinator {
    static let shared = ResourceCoordinator()

    weak var modelManager: ModelManager?
    weak var browserController: BrowserController?

    private var observers: [NSObjectProtocol] = []
    private var isInBackground = false

    private init() {
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleLowMemory()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleEnterBackground()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleEnterForeground()
        })
    }

    // 检索开始前：卸载空闲本地模型，清空 WebView 页面内容，避免模型上下文和网页 DOM 同时占用内存。
    func prepareForSearch() {
        modelManager?.releaseIdleLocalModel()
        browserController?.clearPageContent()
    }

    // 生成开始前：再次清空网页 DOM 和少量内存缓存；本地模型由 ModelManager 单实例串行持有。
    func prepareForGeneration() {
        browserController?.clearPageContent()
        TextBudgetCache.shared.trimMemoryCache(to: 8)
    }

    // 低内存警告：先释放网页内容和文本缓存，再按策略卸载本地模型；远程局域网模型不占用本机模型内存。
    func handleLowMemory() {
        browserController?.clearPageContent()
        TextBudgetCache.shared.clearMemory()
        modelManager?.releaseModel()
    }

    private func handleEnterBackground() {
        isInBackground = true
        modelManager?.releaseModel()
        browserController?.clearPageContent()
    }

    private func handleEnterForeground() {
        isInBackground = false
        modelManager?.reloadIfNeeded()
    }

    var backgroundStateDescription: String {
        return isInBackground ? "后台" : "前台"
    }
}
