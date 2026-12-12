import AVFoundation
import Combine
import Foundation
import Speech

// 按住说话：先在 iPhone 本机把语音转成文字；本地 LLM 与远程聊天接口都只接收这段文字。
final class VoiceInputManager: ObservableObject {
    @Published var transcript: String = ""
    @Published var isRecording: Bool = false
    @Published var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var sessionID: Int = 0
    private var shouldRecord = false
    private var recognizer: SFSpeechRecognizer?

    init() {
        recognizer = makeRecognizer()
    }

    private func makeRecognizer() -> SFSpeechRecognizer? {
        return SFSpeechRecognizer(locale: Locale(identifier: "zh-Hans"))
    }

    func start() {
        errorMessage = nil
        transcript = ""
        shouldRecord = true
        guard let recognizer = recognizer, recognizer.isAvailable else {
            errorMessage = "语音识别当前不可用"
            return
        }

        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            DispatchQueue.main.async {
                guard let self = self, self.shouldRecord else { return }
                guard speechStatus == .authorized else {
                    self.errorMessage = "未授权语音识别"
                    return
                }
                self.requestMicrophone(recognizer: recognizer)
            }
        }
    }

    func stop() {
        shouldRecord = false
        sessionID += 1
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        isRecording = false
    }

    private func requestMicrophone(recognizer: SFSpeechRecognizer) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            errorMessage = "麦克风初始化失败"
            return
        }

        session.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self, self.shouldRecord else { return }
                guard granted else {
                    self.errorMessage = "未授权麦克风"
                    return
                }
                self.beginRecording(recognizer: recognizer)
            }
        }
    }

    private func beginRecording(recognizer: SFSpeechRecognizer) {
        guard shouldRecord else { return }
        stop()
        shouldRecord = true
        sessionID += 1
        let activeSessionID = sessionID

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request

        let node = audioEngine.inputNode
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            errorMessage = "麦克风启动失败"
            return
        }

        isRecording = true
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, activeSessionID == self.sessionID else { return }
                if let result = result {
                    self.transcript = result.bestTranscription.formattedString
                }
                guard let error = error else { return }
                let nsError = error as NSError
                if nsError.domain == "kLSRErrorDomain", nsError.code == 301 {
                    return
                }
                if nsError.domain == "kAFAssistantErrorDomain", nsError.code == 1101 || nsError.code == 1107 {
                    self.recognizer = self.makeRecognizer()
                    self.errorMessage = "语音服务暂时中断，请松开后再试一次"
                } else {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}
