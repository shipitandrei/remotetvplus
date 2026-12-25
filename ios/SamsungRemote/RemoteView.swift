import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var remote: RemoteStore
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(RemotePreferences.deviceIcon) private var deviceIcon = "tv"
    @State private var trayOpen = false
    @State private var keyboardOpen = false
    @State private var touchStart: CGPoint?
    @State private var lastSwipeLocation: CGPoint?
    @State private var heldCommand: RemoteCommand?
    @State private var edgeHoldTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { proxy in
            let canvasWidth = max(proxy.size.width, UIScreen.main.bounds.width)
            let canvasHeight = max(proxy.size.height, UIScreen.main.bounds.height)
            let scale = min(canvasWidth / 591, canvasHeight / 1280)
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer().frame(height: 97 * scale)
                    header(scale: scale)
                    Spacer().frame(height: 50 * scale)
                    touchpad(scale: scale)
                    Spacer().frame(height: 16 * scale)
                    trayToggleButton(scale: scale)
                    Spacer().frame(height: 16 * scale)
                    bottomControls(scale: scale)
                    Spacer().frame(height: 73 * scale)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                if trayOpen {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.16)) {
                                trayOpen = false
                            }
                        }
                    secondaryTray
                        .transition(.scale(scale: 0.92, anchor: .bottom).combined(with: .opacity))
                        .padding(.bottom, (73 + 228 + 70) * scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(width: canvasWidth, height: canvasHeight)
            .ignoresSafeArea(.all)
        }
        .statusBarHidden(true)
        .sheet(isPresented: Binding(get: { remote.selectedTelevision == nil }, set: { _ in })) {
            TVPicker(remote: remote)
        }
        .sheet(isPresented: $keyboardOpen) {
            KeyboardInputView(remote: remote)
                .presentationDetents([.height(130)])
                .presentationDragIndicator(.visible)
        }
        .task { await remote.connectToSavedTelevisionIfPossible() }
    }

    private func header(scale: CGFloat) -> some View {
        HStack(spacing: 25 * scale) {
            Image(systemName: "speaker.slash").font(.system(size: 36 * scale, weight: .regular)).frame(width: 89 * scale, height: 87 * scale).topRemotePlastic(Circle()).contentShape(Circle()).holdable(.mute, remote: remote).accessibilityLabel("Mute").accessibilityAddTraits(.isButton).accessibilityAction { press(.mute) }
            Button { remote.disconnect(); remote.selectedTelevision = nil } label: {
                    HStack(spacing: 11 * scale) { Image(systemName: deviceIcon).font(.system(size: 28 * scale, weight: .regular)); Text(remote.selectedTelevision?.name ?? "Choose a TV").font(.system(size: 31 * scale, weight: .semibold)).foregroundStyle(.white); Image(systemName: "chevron.right").font(.system(size: 28 * scale, weight: .regular)) }
                    .frame(width: 313 * scale, height: 87 * scale).topRemotePlastic(Capsule())
            }.buttonStyle(.plain)
            Image(systemName: "power").font(.system(size: 38 * scale, weight: .regular)).frame(width: 89 * scale, height: 87 * scale).topRemotePlastic(Circle()).contentShape(Circle()).holdable(.power, remote: remote).accessibilityLabel("Power").accessibilityAddTraits(.isButton).accessibilityAction { press(.power) }
        }
        .foregroundStyle(Color.white.opacity(0.56))
    }

    private func touchpad(scale: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 73 * scale, style: .continuous)
            .fill(Color(red: 0.105, green: 0.105, blue: 0.115))
            .overlay {
                if remote.state == .searching {
                    VStack(spacing: 20 * scale) { ProgressView().tint(.gray).scaleEffect(1.25); Text("SEARCHING...").font(.system(size: 25 * scale, weight: .semibold)).foregroundStyle(.secondary) }
                }
            }
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                if touchStart == nil {
                    touchStart = value.startLocation
                    lastSwipeLocation = value.startLocation
                    let x = value.startLocation.x / max(539 * scale, 1)
                    let y = value.startLocation.y / max(728 * scale, 1)
                    let edgeCommand: RemoteCommand? =
                        y < 0.18 ? .up :
                        y > 0.82 ? .down :
                        x < 0.18 ? .left :
                        x > 0.82 ? .right : nil
                    if let edgeCommand {
                        edgeHoldTask?.cancel()
                        edgeHoldTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            guard !Task.isCancelled, heldCommand == nil, touchStart != nil else { return }
                            heldCommand = edgeCommand
                            if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                            remote.begin(edgeCommand)
                        }
                    }
                }
                let anchor = lastSwipeLocation ?? value.startLocation
                let dx = value.location.x - anchor.x
                let dy = value.location.y - anchor.y
                guard max(abs(dx), abs(dy)) >= 18 else { return }
                edgeHoldTask?.cancel()
                edgeHoldTask = nil
                lastSwipeLocation = value.location
                let command: RemoteCommand = abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
                if heldCommand != command {
                    if let heldCommand { remote.end(heldCommand) }
                    if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    heldCommand = command
                    remote.begin(command)
                }
            }.onEnded { value in
                edgeHoldTask?.cancel()
                edgeHoldTask = nil
                let start = touchStart ?? value.startLocation
                let dx = value.location.x - start.x
                let dy = value.location.y - start.y
                if let heldCommand {
                    remote.end(heldCommand)
                } else if max(abs(dx), abs(dy)) < 18 {
                    let x = value.location.x / max(539 * scale, 1)
                    let y = value.location.y / max(728 * scale, 1)
                    press(y < 0.18 ? .up : y > 0.82 ? .down : x < 0.18 ? .left : x > 0.82 ? .right : .select)
                }
                heldCommand = nil
                touchStart = nil
                lastSwipeLocation = nil
            })
            .accessibilityLabel("TV touchpad")
            .accessibilityHint("Swipe to navigate or tap to select")
            .frame(width: 539 * scale, height: 728 * scale)
    }

    private func trayToggleButton(scale: CGFloat) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                trayOpen.toggle()
            }
        } label: {
            HStack(spacing: 7 * scale) {
                Image(systemName: trayOpen ? "xmark" : "keyboard")
                    .font(.system(size: 18 * scale, weight: .medium))
                Text(trayOpen ? "Close" : "More")
                    .font(.system(size: 18 * scale, weight: .medium))
            }
            .foregroundStyle(trayOpen ? Color.white : Color.white.opacity(0.68))
            .padding(.horizontal, 18 * scale)
            .frame(height: 38 * scale)
            .glassCapsule()
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(trayOpen ? "Close controls" : "More controls")
        .accessibilityHint("Show playback and keyboard controls")
    }

    private func bottomControls(scale: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 51 * scale) {
            VStack(spacing: 20 * scale) {
                Image(systemName: "tv")
                    .font(.system(size: 38 * scale, weight: .regular))
                    .frame(width: 104 * scale, height: 104 * scale)
                    .glassCircle()
                    .contentShape(Circle())
                    .holdable(.tv, remote: remote)
                    .accessibilityLabel("TV")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { press(.tv) }
                Image(systemName: "playpause")
                    .font(.system(size: 38 * scale, weight: .regular))
                    .frame(width: 104 * scale, height: 104 * scale)
                    .glassCircle()
                    .contentShape(Circle())
                    .holdable(.playPause, remote: remote)
                    .accessibilityLabel("Play or Pause")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { press(.playPause) }
            }
            Image(systemName: "chevron.left")
                .font(.system(size: 62 * scale, weight: .regular))
                .frame(width: 228 * scale, height: 228 * scale)
                .glassCircle()
                .contentShape(Circle())
                .holdable(.back, remote: remote)
                .accessibilityLabel("Back")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { press(.back) }
            VolumeRocker(scale: scale, remote: remote)
        }
        .frame(width: 539 * scale)
        .foregroundStyle(.secondary)
    }

    private var secondaryTray: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                trayAction("backward.fill", .rewind, "Rewind")
                trayAction("forward.fill", .fastForward, "Fast forward")
            }
            Button {
                trayOpen = false
                keyboardOpen = true
            } label: {
                Image(systemName: "keyboard")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Keyboard")
        }
        .padding(14)
        .frame(width: 220)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.clear)
                .glassEffect(.regular.tint(.black.opacity(0.45)), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7)
        )
    }

    private func trayAction(_ icon: String, _ command: RemoteCommand, _ label: String) -> some View { TrayHoldButton(icon: icon, command: command, label: label, remote: remote) }
    private func press(_ command: RemoteCommand) { if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }; remote.send(command) }
}

private struct VolumeRocker: View {
    let scale: CGFloat
    @ObservedObject var remote: RemoteStore
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @State private var heldCommand: RemoteCommand?
    @State private var touchStartY: CGFloat?
    @State private var dragOffset: CGFloat = 0

    private var width: CGFloat { 104 * scale }
    private var height: CGFloat { 228 * scale }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "chevron.up")
                .font(.system(size: 26 * scale, weight: .semibold))
                .foregroundStyle(heldCommand == .volumeUp ? Color.white : Color.white.opacity(0.65))
                .scaleEffect(heldCommand == .volumeUp ? 1.18 : 1.0)
                .padding(.top, 28 * scale)
            Spacer()
            Text("VOL")
                .font(.system(size: 20 * scale, weight: .semibold, design: .rounded))
                .tracking(1.2 * scale)
                .foregroundStyle(heldCommand != nil ? Color.white : Color.white.opacity(0.75))
            Spacer()
            Image(systemName: "chevron.down")
                .font(.system(size: 26 * scale, weight: .semibold))
                .foregroundStyle(heldCommand == .volumeDown ? Color.white : Color.white.opacity(0.65))
                .scaleEffect(heldCommand == .volumeDown ? 1.18 : 1.0)
                .padding(.bottom, 28 * scale)
        }
        .frame(width: width, height: height)
        .glassCapsule()
        .contentShape(Capsule())
        .offset(y: dragOffset)
        .scaleEffect(heldCommand != nil ? 0.98 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: heldCommand)
        .animation(.spring(response: 0.22, dampingFraction: 0.7), value: dragOffset)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if touchStartY == nil {
                        touchStartY = value.startLocation.y
                        let initial: RemoteCommand = value.startLocation.y < height / 2 ? .volumeUp : .volumeDown
                        heldCommand = initial
                        if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                        remote.begin(initial)
                    }
                    let startY = touchStartY ?? value.startLocation.y
                    let dy = value.location.y - startY
                    dragOffset = max(-14 * scale, min(14 * scale, dy * 0.28))

                    guard abs(dy) >= 16 * scale else { return }
                    let slideCommand: RemoteCommand = dy < 0 ? .volumeUp : .volumeDown
                    if heldCommand != slideCommand {
                        if let previous = heldCommand { remote.end(previous) }
                        heldCommand = slideCommand
                        if hapticsEnabled { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                        remote.begin(slideCommand)
                    }
                }
                .onEnded { _ in
                    finishPress()
                }
        )
        .onDisappear { finishPress() }
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityHint("Tap, hold, or slide up and down to adjust volume")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                remote.send(.volumeUp)
            case .decrement:
                if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                remote.send(.volumeDown)
            @unknown default:
                break
            }
        }
    }

    private func finishPress() {
        if let current = heldCommand {
            remote.end(current)
        }
        heldCommand = nil
        touchStartY = nil
        dragOffset = 0
    }
}

private struct TrayHoldButton: View {
    let icon: String
    let command: RemoteCommand
    let label: String
    @ObservedObject var remote: RemoteStore
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @State private var isPressing = false
    @State private var hapticTask: Task<Void, Never>?

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(isPressing ? Color.white : Color.white.opacity(0.82))
            .frame(minWidth: 44, minHeight: 56)
            .frame(maxWidth: .infinity)
            .glassCapsule()
            .contentShape(Capsule())
            .scaleEffect(isPressing ? 0.95 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: isPressing)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressing else { return }
                        isPressing = true
                        remote.begin(command)
                        startHapticPulse()
                    }
                    .onEnded { _ in
                        finishPress()
                    }
            )
            .onDisappear { finishPress() }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { remote.send(command) }
    }

    private func startHapticPulse() {
        hapticTask?.cancel()
        guard hapticsEnabled else { return }
        hapticTask = Task {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.prepare()
            while !Task.isCancelled && isPressing {
                generator.impactOccurred()
                try? await Task.sleep(for: .milliseconds(180))
            }
        }
    }

    private func finishPress() {
        hapticTask?.cancel()
        hapticTask = nil
        guard isPressing else { return }
        isPressing = false
        remote.end(command)
    }
}

private struct KeyboardInputView: View {
    @ObservedObject var remote: RemoteStore
    @AppStorage("liveKeyboard") private var liveKeyboard = true
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    @State private var text = ""

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { remote.endTextInput(); dismiss() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Close keyboard")
                Spacer()
                Text("Keyboard")
                    .font(.headline)
                Spacer()
                Button("Done") { remote.endTextInput(); dismiss() }
                    .buttonStyle(.glass)
            }

            HStack(spacing: 8) {
                Image(systemName: "character.cursor.ibeam")
                    .foregroundStyle(.secondary)
                TextField("Type on your TV", text: $text)
                    .focused($isFocused)
                    .submitLabel(.return)
                    .onChange(of: text) { _, updatedText in
                        if liveKeyboard { remote.sendText(updatedText) }
                    }
                    .onSubmit(commit)
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear text")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .glassEffect(.regular.interactive(), in: Capsule())

        }
        .padding(12)
        .presentationBackground(.black.opacity(0.82))
        .onAppear { isFocused = true }
    }

    private func commit() {
        if !liveKeyboard { remote.sendText(text) }
        // End Samsung's text-input session before sending Enter; some Tizen TVs
        // ignore KEY_ENTER while SendInputString mode is still active.
        remote.endTextInput()
        remote.send(.select)
        dismiss()
    }
}

private struct TVPicker: View {
    @ObservedObject var remote: RemoteStore
    @State private var manualAddress = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if remote.televisions.isEmpty {
                        if remote.state == .searching {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Looking for TVs nearby")
                            }
                        } else {
                            Text("No TVs found")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(remote.televisions) { television in
                            Button {
                                Task { await remote.connect(to: television) }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "tv")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(television.name.isEmpty ? "Samsung TV" : television.name)
                                        if remote.savedTelevision?.host == television.host {
                                            Text("Last used")
                                                .font(.footnote)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                    Button {
                        remote.search()
                    } label: {
                        Label("Scan Again", systemImage: "arrow.clockwise")
                    }
                    .disabled(remote.state == .searching)
                } header: {
                    Text("Available TVs")
                } footer: {
                    Text("RemoteTV+ looks for your TV on your local network using several discovery methods.")
                }
                Section {
                    TextField("TV address, for example 192.168.1.50", text: $manualAddress).textInputAutocapitalization(.never).keyboardType(.numbersAndPunctuation)
                    Button {
                        let address = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !address.isEmpty else { return }
                        Task { await remote.connect(to: SamsungTV(id: address, name: "Samsung TV", host: address)) }
                    } label: {
                        if remote.state == .connecting || remote.state == .waitingForApproval {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text("Connect")
                        }
                    }
                    .disabled(manualAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || remote.state == .connecting || remote.state == .waitingForApproval)
                    if remote.state == .waitingForApproval { Text("Approve the connection on your TV…").foregroundStyle(.secondary) }
                } header: {
                    Text("Connect another way")
                } footer: {
                    Text("Use this if your TV doesn't appear above.")
                }
                Section {
                    NavigationLink { SettingsView(remote: remote) } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }.navigationTitle("Choose a TV")
        }
    }
}

private struct SettingsView: View {
    @ObservedObject var remote: RemoteStore
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(RemotePreferences.reconnectOnReturn) private var reconnectOnReturn = true
    @AppStorage(RemotePreferences.liveKeyboard) private var liveKeyboard = true
    @AppStorage(RemotePreferences.deviceIcon) private var deviceIcon = "tv"
    @State private var showingForgetConfirmation = false

    var body: some View {
        Form {
            Section {
                Toggle("Haptics", isOn: $hapticsEnabled)
                Toggle("Reconnect when returning", isOn: $reconnectOnReturn)
                Toggle("Live keyboard input", isOn: $liveKeyboard)
                Picker("Device icon", selection: $deviceIcon) {
                    ForEach(DeviceIconOption.allCases) { option in
                        Label(option.title, systemImage: option.rawValue).tag(option.rawValue)
                    }
                }
            } header: {
                Text("Remote")
            } footer: {
                Text("Text appears on your TV as you type. Press Return when you're done.")
            }
            Section("Saved TV") {
                if let television = remote.selectedTelevision ?? remote.savedTelevision {
                    LabeledContent("Name", value: television.name)
                    LabeledContent("Address", value: television.host)
                    LabeledContent("Status", value: connectionStatus)
                    Button("Forget TV", role: .destructive) { showingForgetConfirmation = true }
                } else {
                    Text("No TV saved").foregroundStyle(.secondary)
                }
            }
            Section {
                NavigationLink { ConnectionDiagnosticsView(remote: remote) } label: {
                    Label("Troubleshooting", systemImage: "wrench.and.screwdriver")
                }
            }
            Section {
                NavigationLink { DeveloperCreditView() } label: {
                    Label("About RemoteTV+", systemImage: "info.circle")
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Forget this TV?", isPresented: $showingForgetConfirmation, titleVisibility: .visible) {
            Button("Forget TV", role: .destructive) { remote.forget(remote.selectedTelevision) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("You'll need to pair with this TV again the next time you connect.")
        }
    }

    private var connectionStatus: String {
        switch remote.state {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .waitingForApproval: "Waiting for approval"
        default: "Paired"
        }
    }
}

private struct ConnectionDiagnosticsView: View {
    @ObservedObject var remote: RemoteStore
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        List {
            Section("TV discovery") {
                LabeledContent("Last scan", value: remote.lastDiscoveryDate?.formatted(date: .abbreviated, time: .shortened) ?? "Not run")
                LabeledContent("TVs found", value: "\(remote.lastDiscoveryCount)")
                Text("RemoteTV+ checks your local network in a few different ways so your TV has more chances to appear.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button { remote.search() } label: {
                    Label("Search Again", systemImage: "arrow.clockwise")
                }
            }
            Section("Connection") {
                LabeledContent("State", value: stateDescription)
                if let television = remote.selectedTelevision {
                    LabeledContent("Host", value: television.host)
                }
                Button {
                    testing = true
                    testResult = nil
                    Task {
                        let reachable = await remote.testConnection()
                        await MainActor.run {
                            testing = false
                            testResult = reachable ? "TV responded" : "No response"
                        }
                    }
                } label: {
                    if testing { ProgressView() } else { Label("Test Connection", systemImage: "bolt.horizontal") }
                }
                .disabled((remote.selectedTelevision ?? remote.savedTelevision) == nil || testing)
                if let testResult { Text(testResult).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Troubleshooting")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var stateDescription: String {
        switch remote.state {
        case .idle: "Idle"
        case .searching: "Searching"
        case .connecting: "Connecting"
        case .waitingForApproval: "Waiting for approval"
        case .connected: "Connected"
        case .disconnected: "Disconnected"
        case .failed: "Failed"
        }
    }
}

private struct DeveloperCreditView: View {
    var body: some View {
        VStack(spacing: 18) {
            Image("RemoteTVIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("RemoteTV+")
                .font(.title2.weight(.semibold))
            Text("Made by shipitandrei")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("My first Swift project 😉")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")")
                .font(.footnote)
                .foregroundStyle(.tertiary)
            Spacer()
            Text("Better check up, check up on the tele tonight")
                .font(.footnote.italic())
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
        .navigationTitle("About RemoteTV+")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private enum RemotePreferences {
    static let hapticsEnabled = "hapticsEnabled"
    static let reconnectOnReturn = "reconnectOnReturn"
    static let liveKeyboard = "liveKeyboard"
    static let deviceIcon = "deviceIcon"
}

private enum DeviceIconOption: String, CaseIterable, Identifiable {
    case tv = "tv"
    case tvFill = "tv.fill"
    case playTV = "play.tv"
    case appleTV = "appletv"
    case appleTVFill = "appletv.fill"
    case appleTVRemote = "appletvremote.gen4"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tv: "TV"
        case .tvFill: "TV (Filled)"
        case .playTV: "Play TV"
        case .appleTV: "Apple TV"
        case .appleTVFill: "Apple TV (Filled)"
        case .appleTVRemote: "Apple TV Remote"
        }
    }
}

private extension View {
    func holdable(_ command: RemoteCommand, remote: RemoteStore) -> some View {
        onLongPressGesture(minimumDuration: 0.25, maximumDistance: 30, pressing: { isPressing in
            if isPressing {
                if UserDefaults.standard.bool(forKey: RemotePreferences.hapticsEnabled) || UserDefaults.standard.object(forKey: RemotePreferences.hapticsEnabled) == nil {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                remote.begin(command)
            } else {
                remote.end(command)
            }
        }, perform: {})
    }

    func topRemotePlastic<S: Shape>(_ shape: S) -> some View {
        glassEffect(.regular.tint(.black.opacity(0.16)).interactive(), in: shape)
            .overlay {
                shape.stroke(Color.white.opacity(0.045), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
    }

    func glassCircle() -> some View {
        glassEffect(.regular.tint(.black.opacity(0.16)).interactive(), in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
    }
    func glassCapsule() -> some View {
        glassEffect(.regular.tint(.black.opacity(0.16)).interactive(), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
    }
}
