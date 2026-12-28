import SwiftUI

struct RaceSettlement: View {
    let game: FriendRace
    let send: (FriendCommand) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Label("竞赛", systemImage: "chevron.left").font(.headline).frame(minHeight: 44)
                }
                Spacer()
                Text("竞赛结算").font(.headline)
                Spacer()
                CodeLabel("FINAL").foregroundStyle(Color.muted).frame(minWidth: 52)
            }.padding(.horizontal, Spacing.page)
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.page) {
                    FinishPoster(game: game)
                    VStack(alignment: .leading, spacing: 8) {
                        Subhead(title: game.title)
                        HStack(spacing: 4) {
                            Text(game.date(forDay: 0), format: .dateTime.month().day())
                            Text("–")
                            Text(game.finalDay, format: .dateTime.month().day())
                            Text("· 北京时间")
                        }.font(.caption).foregroundStyle(Color.muted).environment(\.timeZone, FriendRace.zone)
                    }.padding(.horizontal, Spacing.page)
                    RaceScores(game: game, showDays: true, send: send).padding(.horizontal, Spacing.page)
                    Button("返回竞赛", action: close).buttonStyle(PillStyle()).padding(Spacing.page)
                }
            }
        }.background(Color.canvas)
    }
}

private struct FinishPoster: View {
    let game: FriendRace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var playing = false

    private var failed: Bool { game.outcome == .defeat }
    private var color: Color {
        switch game.outcome {
        case .victory: .volt
        case .defeat: Color(rgb: 0xFF613E)
        case .draw, .placed: .ink
        }
    }
    private var headline: String {
        switch game.outcome {
        case .victory: game.tied ? "并列冠军" : "胜利！"
        case .defeat: "惜败！"
        case .draw: "平局！"
        case .placed: "第 \(game.myRank) 名"
        }
    }
    private var mark: String {
        switch game.outcome {
        case .victory: "trophy.fill"
        case .defeat: "cloud.bolt.rain.fill"
        case .draw: "equal.circle.fill"
        case .placed: "medal.fill"
        }
    }
    private var caption: String {
        switch game.outcome {
        case .victory: game.tied ? "不分伯仲，一起登顶" : "七天挑战，拿下第一"
        case .defeat: "这次落后，下次再战"
        case .draw: "同样的次数，同样的坚持"
        case .placed: "七天挑战完成"
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/30, paused: !playing || reduceMotion)) { timeline in
            let elapsed = playing && !reduceMotion ? max(0, timeline.date.timeIntervalSince(start)) : 3
            let impact = elapsed < 1 ? exp(-elapsed * 7) * cos(elapsed * 13) : 0
            let shake = failed ? 14 * sin(elapsed * 55) * max(0, 1 - elapsed / 0.7) : 0
            ZStack {
                color
                FinishBurst(failed: failed, elapsed: elapsed).accessibilityHidden(true)
                VStack(spacing: 2) {
                    Image(systemName: mark).font(.system(size: 62, weight: .black))
                        .rotationEffect(.degrees(failed ? 12 : -10)).accessibilityHidden(true)
                    Text(headline).font(.heading(86)).tracking(-4).lineLimit(1).minimumScaleFactor(0.55)
                        .rotationEffect(.degrees(failed ? 6 : -6))
                    Text(caption).font(.headline.bold()).padding(.top, 10)
                }
                .padding(.horizontal, 20)
                .scaleEffect(1 + (failed ? 1.2 : -0.88) * impact)
                .offset(x: shake, y: (failed ? -90 : 80) * impact)
            }.foregroundStyle(Color.canvas).frame(height: 288).clipped()
        }
        .task {
            guard !reduceMotion else { return }
            start = .now
            playing = true
            try? await Task.sleep(for: .seconds(3))
            playing = false
        }
        .sensoryFeedback(failed ? .impact(weight: .heavy) : .success, trigger: playing) { _, started in started }
    }
}

// Confetti shoots out from the trophy; on a loss, dark shards streak down on a diagonal.
private struct FinishBurst: View {
    let failed: Bool
    let elapsed: Double

    var body: some View {
        Canvas { context, size in
            let t = min(1, elapsed / 3)
            rays(&context, width: size.width, height: size.height, time: t)
            particles(&context, width: size.width, height: size.height, time: t)
        }
    }

    private func rays(_ context: inout GraphicsContext, width: Double, height: Double, time t: Double) {
        for i in 0..<40 {
            let angle = Double(i) * .pi / 20
            let radius: Double = i.isMultiple(of: 2) ? 126 : 168
            let reach = radius + 12 * sin(angle * 11 + t * 6 * Double.pi)
            var ray = Path()
            ray.move(to: CGPoint(x: width / 2 + cos(angle) * reach, y: height / 2 + sin(angle) * reach))
            for side in [-0.04,0.04] {
                ray.addLine(to: CGPoint(x: width / 2 + cos(angle + side) * 430, y: height / 2 + sin(angle + side) * 430))
            }
            ray.closeSubpath()
            context.fill(ray, with: .color(.black.opacity(i.isMultiple(of: 3) ? 0.18 : 0.08)))
        }
    }

    private func particles(_ context: inout GraphicsContext, width: Double, height: Double, time t: Double) {
        for i in 0..<64 {
            let seed = Double(i)
            let phase = (seed * 0.618 + t * 2).truncatingRemainder(dividingBy: 1)
            let x: Double, y: Double
            if failed {
                x = (seed * 0.37).truncatingRemainder(dividingBy: 1) * (width + 90) - 90 * phase
                y = phase * (height + 70) - 35
            } else {
                let angle = seed * 2.4
                let radius = 54 + phase * 240
                x = width / 2 + cos(angle) * radius * 1.25
                y = height / 2 + sin(angle) * radius + 75 * phase * phase
            }
            guard abs(x - width / 2) > width * 0.34 || abs(y - height / 2) > 115 else { continue }
            var piece = context
            piece.translateBy(x: x, y: y)
            piece.rotate(by: .radians(failed ? 0.26 : seed + t * 14))
            let shape = CGRect(x: -2, y: -6, width: i.isMultiple(of: 2) ? 4 : 7, height: failed ? 32 : 13)
            piece.fill(Path(shape), with: .color(i.isMultiple(of: 4) ? .white : .black))
        }
    }
}
