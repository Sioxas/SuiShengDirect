import SwiftUI

// The AirPlay exchange waits on a worker thread. Only the remote control
// supplies the code, and it stays in memory until the exchange finishes.
private final class CodeRequest {
    private let condition = NSCondition()
    private var answered = false
    private var value: String?

    func finish(_ code: String?) {
        condition.lock()
        defer { condition.unlock() }
        guard !answered else { return }
        value = code
        answered = true
        condition.signal()
    }

    func read() throws -> String {
        let deadline = Date().addingTimeInterval(85)
        condition.lock()
        defer { value = nil; condition.unlock() }
        while !answered && condition.wait(until: deadline) {}
        answered = true
        guard let value else { throw Failure("已取消或超时") }
        return value
    }
}

struct LocalPairing: View {
    var onSuccess: () -> Void
    var onCancel: () -> Void
    @State private var request: CodeRequest?
    @State private var code = ""
    @State private var prompt = "配对后，随声可以读取投放到这台电视的音乐。"
    @State private var waiting = false

    var body: some View {
        VStack(spacing: 28) {
            Text("配对这台 Apple TV").font(.title)
            Text(prompt).foregroundStyle(.secondary)
            if let request {
                if waiting {
                    SecureField("四位配对码", text: $code)
                        .keyboardType(.numberPad)
                        .onChange(of: code) { _, new in
                            code = String(new.filter { $0.isASCII && $0.isNumber }.prefix(4))
                        }
                    Button("确认配对") {
                        waiting = false
                        prompt = "正在验证…"
                        request.finish(code)
                        code = ""
                    }.disabled(code.count != 4)
                } else {
                    ProgressView()
                }
            } else {
                Button("显示配对码", action: start)
            }
            Button("返回") { cancel(); onCancel() }
        }
        .frame(maxWidth: 950)
        .onDisappear(perform: cancel)
    }

    private func cancel() {
        request?.finish(nil)
        request = nil
        waiting = false
        code = ""
    }

    private func start() {
        let exchange = CodeRequest()
        request = exchange
        prompt = "正在请求配对码…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try Diagnostics.pair("127.0.0.1") {
                    DispatchQueue.main.async {
                        guard request === exchange else { return }
                        waiting = true
                        prompt = "请输入电视显示的四位数字。"
                    }
                    return try exchange.read()
                }
                DispatchQueue.main.async {
                    guard request === exchange else { return }
                    cancel()
                    onSuccess()
                }
            } catch {
                DispatchQueue.main.async {
                    guard request === exchange else { return }
                    cancel()
                    prompt = "配对未完成，请重新获取配对码。"
                }
            }
        }
    }
}
