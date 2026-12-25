import AudioToolbox
import MessageUI
import SwiftUI

/// The SOS screen: tap (or press and hold) the big button, then a 10-second
/// countdown that buzzes every second and can be slid away. At zero your
/// family gets an alert with where you are, and the next screen offers to
/// call 911 and text your emergency contacts.
struct SOSFlowView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// Practice: the countdown and buzzing happen, but nothing is sent.
    var practice = false

    enum Stage { case ready, counting, sent }
    @State private var stage: Stage = .ready
    @State private var left = 10
    @State private var problem: String?
    @State private var texting = false
    @State private var textBody = ""
    @State private var showInfo = false
    @State private var pulse = false

    private var safety: SafetyCenter { app.safety }
    private var family: [Driver] { app.peopleOnMap.map(\.driver).filter { $0.userId != app.profile?.userId } }
    private var reach: Int { (app.isConnected || app.isDemo ? family.count : 0) + safety.contacts.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if stage != .counting {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 20, weight: .semibold)) }
                        .accessibilityLabel("Close")
                } else { Color.clear.frame(width: 24) }
                Spacer()
                Text("SOS").font(.rounded(19, .semibold))
                Spacer()
                Button { showInfo = true } label: { Image(systemName: "info.circle").font(.system(size: 22)) }
                    .accessibilityLabel("How SOS works")
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 22)
            .padding(.top, 20)

            switch stage {
            case .ready: readyView
            case .counting: countdownView
            case .sent: sentView
            }
        }
        .background(Color.hubBackground.ignoresSafeArea())
        .fontDesign(.rounded)
        .interactiveDismissDisabled(stage == .counting)
        .sheet(isPresented: $showInfo) { SOSIntroView() }
        .sheet(isPresented: $texting) {
            MessageComposer(recipients: safety.contacts.map(\.phone), text: textBody).ignoresSafeArea()
        }
        .task(id: stage) {
            guard stage == .counting else { return }
            left = 10
            while left > 0 && stage == .counting {
                // A buzz each second, like a heartbeat, until it sends.
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(for: .seconds(1))
                if stage != .counting { return }
                left -= 1
            }
            if stage == .counting { await send() }
        }
    }

    // MARK: Ready

    private var readyView: some View {
        VStack(spacing: 0) {
            Spacer()
            Button {
                start()
            } label: {
                ZStack {
                    Circle().fill(Color.red.opacity(0.12)).frame(width: 290, height: 290)
                        .scaleEffect(pulse ? 1.04 : 0.96)
                    Circle().fill(Color.red.gradient).frame(width: 220, height: 220)
                        .shadow(color: .red.opacity(0.35), radius: 16, y: 6)
                    VStack(spacing: 6) {
                        Text("Tap to\nsend SOS").font(.sentient(34, .bold)).multilineTextAlignment(.center)
                        Text("(or press and hold)").font(.rounded(15))
                    }
                    .foregroundStyle(.white)
                }
            }
            .buttonStyle(PressableStyle())
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.8).onEnded { _ in start() })
            .accessibilityLabel("Send SOS")
            .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever()) { pulse = true } }
            Spacer()
            VStack(spacing: 10) {
                if !family.isEmpty && (app.isConnected || app.isDemo) {
                    AvatarStack(drivers: Array(family.prefix(5)), size: 44)
                }
                Text(reach == 0
                     ? "Add emergency contacts or a family server so your SOS reaches someone. You can always call 911."
                     : "Your SOS will go to \(reach) \(reach == 1 ? "person" : "people")")
                    .font(.rounded(16)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
            .padding(.bottom, 20)
            Button {
                if let url = URL(string: "tel://911") { openURL(url) }
            } label: {
                Label("Call 911 now", systemImage: "phone.fill")
                    .font(.rounded(18, .bold))
                    .foregroundStyle(Color.important)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Color.red.opacity(0.12), in: Capsule())
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
    }

    private func start() {
        guard stage == .ready else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .counting }
    }

    // MARK: Countdown

    private var countdownView: some View {
        VStack(spacing: 24) {
            VStack(spacing: 10) {
                Text("Slide to cancel").font(.sentient(30, .bold))
                Text("In \(left) seconds your SOS and location go to your family\(safety.contacts.isEmpty ? "" : ", and you can text your emergency contacts").")
                    .font(.rounded(17)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 26)
            }
            .padding(.top, 30)
            ZStack {
                Circle().fill(Color.red.opacity(0.15)).frame(width: 190, height: 190)
                    .scaleEffect(left.isMultiple(of: 2) ? 1.06 : 0.94)
                Circle().fill(Color.red.gradient).frame(width: 150, height: 150)
                Text("\(left)")
                    .font(.figure(72))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: left)
            Spacer()
            // In real trouble? Call now; your family is still alerted.
            Button {
                if let url = URL(string: "tel://911") { openURL(url) }
            } label: {
                Label("Call 911 now", systemImage: "phone.fill")
                    .font(.rounded(19, .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(Color.red, in: Capsule())
            }
            .padding(.horizontal, 22)
            SlideToCancel {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .ready }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
    }

    private func send() async {
        if practice {
            problem = nil
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .sent }
            textBody = await safety.emergencyText(kind: "sos", at: await safety.currentLocation())
            return
        }
        let spot = await safety.currentLocation()
        // Family sees the address and battery, not just a map pin.
        let note = await safety.sosNote(at: spot)
        problem = await safety.sendSOS(location: spot, message: note)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .sent }
        // Have the text ready: one tap sends it.
        textBody = await safety.emergencyText(kind: "sos", at: spot)
        if !practice && !safety.contacts.isEmpty && MFMessageComposeViewController.canSendText() { texting = true }
    }

    // MARK: Sent

    private var sentView: some View {
        VStack(spacing: 16) {
            Image(systemName: problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 64))
                .foregroundStyle(problem == nil ? Color.brand : Color.important)
                .padding(.top, 30)
            Text(practice ? "Practice done: nothing was sent" : problem == nil ? "Your family has been alerted" : "Your family alert didn't send")
                .font(.sentient(28, .bold)).multilineTextAlignment(.center)
            Text(practice ? "For real, your family would get an alert now, and your emergency contacts' text would be ready to send." : problem ?? "They can see where you are. Stay where you are if it's safe.")
                .font(.rounded(16)).foregroundStyle(problem == nil ? Color.secondary : Color.important)
                .multilineTextAlignment(.center).padding(.horizontal, 26)
            Spacer()
            VStack(spacing: 12) {
                Button {
                    if practice { problem = "Practice: this would call 911."; return }
                    if let url = URL(string: "tel://911") { openURL(url) }
                } label: {
                    Label("Call 911", systemImage: "phone.fill")
                        .font(.rounded(22, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(Color.red, in: Capsule())
                }
                if !safety.contacts.isEmpty {
                    Button { texting = true } label: {
                        Label("Text my emergency contacts", systemImage: "message.fill")
                            .font(.rounded(17, .bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Color.brand, in: Capsule())
                    }
                    .disabled(!MFMessageComposeViewController.canSendText())
                }
                Button {
                    Task {
                        if !practice { await safety.imOK() }
                        dismiss()
                    }
                } label: {
                    Text("I'm safe: cancel my SOS")
                        .font(.rounded(17, .bold)).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.chip, in: Capsule())
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
        }
    }
}

/// A slider you drag all the way to cancel, so a bump can't cancel by mistake.
struct SlideToCancel: View {
    let onCancel: () -> Void
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 64
            let track = geo.size.width - knob - 8
            ZStack(alignment: .trailing) {
                Capsule().fill(Color.strong)
                Text("Slide to cancel SOS")
                    .font(.rounded(19, .bold))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .opacity(1 - Double(-offset / track))
                Circle()
                    .fill(Color.red)
                    .frame(width: knob, height: knob)
                    .overlay(Image(systemName: "arrow.left").font(.system(size: 24, weight: .bold)).foregroundStyle(.white))
                    .padding(4)
                    .offset(x: offset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in offset = min(0, max(-track, value.translation.width)) }
                            .onEnded { _ in
                                if -offset > track * 0.85 {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    onCancel()
                                }
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { offset = 0 }
                            }
                    )
            }
        }
        .frame(height: 72)
        .accessibilityElement()
        .accessibilityLabel("Cancel SOS")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onCancel() }
    }
}
