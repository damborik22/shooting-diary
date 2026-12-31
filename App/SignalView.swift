import AVFoundation
import SwiftUI

/// A start beep after a random wait, and a second one when the time is up
struct SignalView: View {
    let useTime: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("signalLimit") private var limit = 3.0
    @AppStorage("signalShortest") private var shortest = 2.0
    @AppStorage("signalLongest") private var longest = 4.0
    @AppStorage("signalRepeats") private var repeats = 1
    @State private var run: Task<Void, Never>?
    @State private var status = ""
    @State private var player: AVAudioPlayer?

    var body: some View {
        NavigationStack {
            Page {
                VStack(spacing: 4) {
                    Text(limit > 0 ? Num.text(limit, digits: 1, always: true) : "–").font(.number(76)).monospacedDigit()
                    Text(run == nil ? "sekund od signálu do konce" : status).foregroundStyle(run == nil ? Color.dim : Color.link)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                Card(padding: 4) {
                    step("Časový limit", $limit, 0...60, by: 0.5, limit > 0 ? "\(Num.text(limit)) s" : "bez limitu")
                    Line()
                    step("Nejkratší čekání", $shortest, 1...10, by: 0.5, "\(Num.text(shortest)) s")
                    Line()
                    step("Nejdelší čekání", $longest, 1...15, by: 0.5, "\(Num.text(longest)) s")
                    Line()
                    Stepper(value: $repeats, in: 1...20) { Fact("Opakování", "\(repeats)×") }
                }
                .disabled(run != nil).opacity(run == nil ? 1 : 0.5)
                Text("Signál zazní i se ztlumeným telefonem. Hlasitost nastav tak, abys ho slyšel přes chrániče.").font(.text(14)).foregroundStyle(Color.dim)
                if limit > 0 { Button("Zapsat limit \(Num.text(limit)) s jako čas drillu") { useTime(limit); dismiss() }.buttonStyle(Second()) }
            }
            .footer { Button(run == nil ? "Spustit" : "Zastavit") { run == nil ? start() : stop() }.buttonStyle(Main()) }
            .navigationTitle("Startovní signál").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { dismiss() } } }
            .onChange(of: shortest) { _, new in longest = max(longest, new) }
            .onChange(of: longest) { _, new in shortest = min(shortest, new) }
        }
        .onDisappear { stop() }
        .interactiveDismissDisabled(run != nil)
    }

    private func step(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, by step: Double, _ text: String) -> some View {
        Stepper(value: value, in: range, step: step) { Fact(name, text) }
    }

    private func start() {
        UIApplication.shared.isIdleTimerDisabled = true
        run = Task {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
                try AVAudioSession.sharedInstance().setActive(true)
                // both beeps are in one sound, so the time between them is exact
                let sound = try AVAudioPlayer(data: Beep.sound(limit: limit))
                sound.volume = 1
                sound.prepareToPlay()
                player = sound
                for i in 1...repeats {
                    status = repeats > 1 ? "Připrav se, \(i). z \(repeats)" : "Připrav se"
                    try await Task.sleep(for: .seconds(.random(in: shortest...max(shortest, longest)) + 1))
                    status = "Teď!"
                    sound.currentTime = 0
                    sound.play()
                    try await Task.sleep(for: .seconds(sound.duration + 0.5))
                }
            } catch is CancellationError {} catch { status = error.localizedDescription }
            if !Task.isCancelled { stop() }
        }
    }

    private func stop() {
        guard run != nil else { return }
        run?.cancel()
        run = nil
        player?.stop()
        player = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

enum Beep {
    /// A WAV file: a beep at the start and, with a limit, a lower one at its end
    static func sound(limit: Double) -> Data {
        let rate = 44100, length = 0.35
        var samples = [Int16](repeating: 0, count: Int((max(0, limit) + length) * Double(rate)))
        func add(_ pitch: Double, at start: Double) {
            for i in 0..<Int(length * Double(rate)) {
                let at = Int(start * Double(rate)) + i, t = Double(i) / Double(rate)
                guard at < samples.count else { return }
                // a slightly square wave is louder than a plain one; the ends are softened against clicks
                let edge = min(1, min(t, length - t) / 0.004)
                samples[at] = Int16(max(-1, min(1, sin(2 * .pi * pitch * t) * 1.8)) * edge * 32000)
            }
        }
        add(2300, at: 0)
        if limit > 0 { add(1700, at: limit) }
        func bytes(_ value: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8(value >> (8 * $0) & 255) }) }
        var file = Data("RIFF".utf8) + bytes(36 + samples.count * 2, 4)
        file += Data("WAVEfmt ".utf8) + bytes(16, 4) + bytes(1, 2) + bytes(1, 2)
        file += bytes(rate, 4) + bytes(rate * 2, 4) + bytes(2, 2) + bytes(16, 2)
        file += Data("data".utf8) + bytes(samples.count * 2, 4)
        samples.withUnsafeBytes { file.append(contentsOf: $0) }
        return file
    }
}
