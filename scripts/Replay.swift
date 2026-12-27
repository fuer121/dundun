// swiftc Core/MotionDetector.swift scripts/Replay.swift -o .build/replay
// .build/replay <单段诊断文件.json>
import Foundation

@main
struct Replay {
    private struct Trace: Decodable {
        let profile: MotionProfile?
        let frames: [MotionSample]
        let detected: Int?
    }

    static func main() {
        guard CommandLine.arguments.count == 2 else { fail("用法：replay <单段诊断文件.json>") }
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let data = try? Data(contentsOf: file) else { fail("无法读取诊断文件，请检查路径和权限。") }
        guard let trace = try? JSONDecoder().decode(Trace.self, from: data) else {
            fail("诊断文件格式错误，请检查 JSON 和动作字段。")
        }
        guard let first = trace.frames.first else { fail("诊断文件中没有动作采样。") }

        var detector = MotionDetector(profile: trace.profile)
        var accepted = 0, rejected = 0
        var calibrating = trace.profile == nil
        for frame in trace.frames {
            let time = String(format: "%6.2f 秒", frame.timestamp - first.timestamp)
            let wasTracking = detector.tracking
            let event = detector.ingest(frame)
            if wasTracking != detector.tracking {
                print(time, detector.tracking ? "开始跟踪" : "回到等待")
            } else if event != nil && detector.tracking {
                print(time, "分隔连续动作")
            }
            switch event {
            case .rep:
                if calibrating {
                    print(time, "校准 \(detector.progress)/3")
                } else {
                    accepted += 1
                    print(time, "计入第 \(accepted) 次")
                }
            case .calibrated:
                calibrating = false
                print(time, "校准完成")
            case .rejected(let reason):
                rejected += 1
                print(time, "未计入：\(reason)")
            case nil: break
            }
        }
        if detector.tracking { print("采样结束时仍在跟踪，末次动作尚未确认。") }
        let original = trace.detected.map { "；手表原始计数 \($0) 次" } ?? ""
        print("回放：计入 \(accepted) 次，未计入 \(rejected) 次\(original)。")
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
