import AudioToolbox
import AVFoundation
import Foundation

/// Plays a loud repeating sound and buzzes, so a lost phone can be found.
/// Used when someone in the family taps "Ring phone".
@MainActor
final class PhoneRinger {
    static let shared = PhoneRinger()
    private var timer: Timer?
    private var stopAt = Date()

    func start(seconds: TimeInterval = 30) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        stopAt = Date().addingTimeInterval(seconds)
        ring()
        timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { _ in
            Task { @MainActor in PhoneRinger.shared.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        if Date() >= stopAt { stop() } else { ring() }
    }

    private func ring() {
        AudioServicesPlayAlertSound(1005)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
}
