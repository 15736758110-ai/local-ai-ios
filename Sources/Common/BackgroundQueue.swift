import Foundation

// 后台任务调度：重任务（模型推理、网络、文件解析、页面抓取）统一放后台队列；
// 主线程只负责界面渲染。回调回到主队列，保证 SwiftUI 状态更新在主线程执行。
enum BackgroundQueue {
    static let worker = DispatchQueue(label: "com.localaiapp.worker", qos: .userInitiated, attributes: .concurrent)

    // 后台队列标识；供调试日志与任务归属排查使用。
    static let queueLabel = "com.localaiapp.worker"

    // 后台队列标识字符数；供调试日志与队列归属估算。
    static var queueLabelCharacterCount: Int {
        return queueLabel.count
    }

    // 在后台队列执行闭包；完成后回到主线程回调结果。
    static func run<T>(_ work: @escaping () throws -> T, completion: @escaping (Result<T, Error>) -> Void) {
        worker.async {
            let result: Result<T, Error>
            do {
                let value = try work()
                result = .success(value)
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    // 纯后台执行，不回主线程；用于资源释放、缓存清理等无界面依赖的操作。
    static func performBackground(_ work: @escaping () -> Void) {
        worker.async {
            work()
        }
    }

    // 后台串行执行文件写入；避免多个拼装 / 保存任务并发写同一工程目录。
    static func performSerialWrite(_ work: @escaping () -> Void) {
        worker.async(flags: .barrier) {
            work()
        }
    }
}
