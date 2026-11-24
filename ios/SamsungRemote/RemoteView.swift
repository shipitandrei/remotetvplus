import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var remote: RemoteStore
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @State private var trayOpen = false
    @State private var keyboardOpen = false
    @State private var touchStart: CGPoint?
    @State private var heldCommand: RemoteCommand?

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
                    Spacer().frame(height: 70 * scale)
                    bottomControls(scale: scale)
                    Spacer().frame(height: 73 * scale)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: canvasWidth, height: canvasHeight)
            .ignoresSafeArea(.all)
        }
        .statusBarHidden(true)
        .sheet(isPresented: Binding(get: { remote.selectedTelevision == nil }, set: { _ in })) {
            TVPicker(remote: remote)
        }
        .sheet(isPresented: $trayOpen) {
            secondaryTray
                .presentationDetents([.height(230)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $keyboardOpen) {
            KeyboardInputView(remote: remote)
                .presentationDetents([.height(160)])
                .presentationDragIndicator(.visible)
        }
        .task { remote.search() }
    }

    private func header(scale: CGFloat) -> some View {
        HStack(spacing: 25 * scale) {
            Button { press(.mute) } label: { Image(systemName: "speaker.slash").font(.system(size: 36 * scale, weight: .regular)).frame(width: 89 * scale, height: 87 * scale).glassCircle() }.buttonStyle(.plain).holdable(.mute, remote: remote)
            Button { remote.disconnect(); remote.selectedTelevision = nil } label: {
                    HStack(spacing: 10 * scale) { Text(remote.selectedTelevision?.name ?? "Choose a TV").font(.system(size: 30 * scale, weight: .semibold)).foregroundStyle(.white); Image(systemName: "chevron.right").font(.system(size: 29 * scale, weight: .regular)) }
                    .frame(width: 313 * scale, height: 87 * scale).glassCapsule()
            }.buttonStyle(.plain)
            Button { press(.power) } label: { Image(systemName: "power").font(.system(size: 38 * scale, weight: .regular)).frame(width: 89 * scale, height: 87 * scale).glassCircle() }.buttonStyle(.plain).holdable(.power, remote: remote)
        }
        .foregroundStyle(Color.white.opacity(0.62))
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
                if touchStart == nil { touchStart = value.startLocation }
                let start = touchStart ?? value.startLocation
                let dx = value.location.x - start.x
                let dy = value.location.y - start.y
                guard max(abs(dx), abs(dy)) >= 18 else { return }
                let command: RemoteCommand = abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
                if heldCommand != command {
                    if let heldCommand { remote.end(heldCommand) }
                    if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    heldCommand = command
                    remote.begin(command)
                }
            }.onEnded { value in
                let start = touchStart ?? value.startLocation
                let dx = value.location.x - start.x
                let dy = value.location.y - start.y
                if max(abs(dx), abs(dy)) < 18 {
                    let x = value.location.x / max(539 * scale, 1)
                    let y = value.location.y / max(728 * scale, 1)
                    press(y < 0.18 ? .up : y > 0.82 ? .down : x < 0.18 ? .left : x > 0.82 ? .right : .select)
                } else if let heldCommand { remote.end(heldCommand) }
                heldCommand = nil
                touchStart = nil
            })
            .accessibilityLabel("TV touchpad")
            .accessibilityHint("Swipe to navigate or tap to select")
            .frame(width: 539 * scale, height: 728 * scale)
    }

    private func bottomControls(scale: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 51 * scale) {
            Button { press(.playPause) } label: { Image(systemName: "playpause.fill").font(.system(size: 39 * scale, weight: .regular)).frame(width: 133 * scale, height: 133 * scale).glassCircle() }.buttonStyle(.plain).holdable(.playPause, remote: remote)
            ZStack {
                Button { press(.back) } label: { Image(systemName: "chevron.left").font(.system(size: 56 * scale, weight: .regular)).frame(width: 174 * scale, height: 174 * scale).glassCircle() }.buttonStyle(.plain).holdable(.back, remote: remote)
                Button("Tray") { trayOpen = true }.font(.system(size: 18 * scale, weight: .semibold)).buttonStyle(.plain).padding(.horizontal, 20 * scale).padding(.vertical, 10 * scale).glassCapsule().offset(y: -120 * scale).accessibilityHint("Show more remote controls")
            }
            Button { press(.tv) } label: { Image(systemName: "tv").font(.system(size: 39 * scale, weight: .regular)).frame(width: 133 * scale, height: 133 * scale).glassCircle() }.buttonStyle(.plain).holdable(.tv, remote: remote)
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(.secondary)
    }

    private var secondaryTray: some View {
        VStack(spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                trayAction("line.3.horizontal", .menu, "Menu"); trayAction("backward.fill", .rewind, "Rewind"); trayAction("forward.fill", .fastForward, "Fast forward")
                trayAction("minus", .volumeDown, "Volume down"); trayAction("rectangle.on.rectangle", .input, "Input"); trayAction("plus", .volumeUp, "Volume up")
            }
            Button { keyboardOpen = true; trayOpen = false } label: {
                Label("Keyboard", systemImage: "keyboard")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glass)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func trayAction(_ icon: String, _ command: RemoteCommand, _ label: String) -> some View { Button { press(command) } label: { Image(systemName: icon).frame(minWidth: 44, minHeight: 44) }.buttonStyle(.glass).holdable(command, remote: remote).accessibilityLabel(label) }
    private func press(_ command: RemoteCommand) { if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }; remote.send(command) }
}

private struct KeyboardInputView: View {
    @ObservedObject var remote: RemoteStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    @State private var text = ""

    var body: some View {
        VStack(spacing: 12) {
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
                    .onChange(of: text) { _, updatedText in remote.sendText(updatedText) }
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

            HStack(spacing: 6) {
                Circle()
                    .fill(remote.state == .connected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(remote.state == .connected ? "Live input" : "Not connected")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Return to submit")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .presentationBackground(.black.opacity(0.82))
        .onAppear { isFocused = true }
    }

    private func commit() {
        remote.send(.select)
        remote.endTextInput()
        dismiss()
    }
}

private struct TVPicker: View {
    @ObservedObject var remote: RemoteStore
    @State private var manualAddress = ""
    var body: some View {
        NavigationStack {
            List {
                if remote.televisions.isEmpty {
                    Section { Text(remote.state == .searching ? "Searching for Samsung TVs…" : "No TVs found on this network.").foregroundStyle(.secondary); Button("Search again") { remote.search() } }
                } else {
                    Section("Available TVs") { ForEach(remote.televisions) { television in Button(television.name.isEmpty ? "Samsung TV" : television.name) { Task { await remote.connect(to: television) } } } }
                }
                Section("Connect by IP") {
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
                }
                Section {
                    NavigationLink { SettingsView() } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }.navigationTitle("Choose a TV")
        }
    }
}

private struct SettingsView: View {
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("reconnectOnReturn") private var reconnectOnReturn = true

    var body: some View {
        Form {
            Section {
                Toggle("Haptics", isOn: $hapticsEnabled)
                Toggle("Reconnect when returning", isOn: $reconnectOnReturn)
            } header: {
                Text("Remote")
            } footer: {
                Text("Reconnects to your last TV when the app returns to the foreground.")
            }
            Section {
                NavigationLink { DeveloperCreditView() } label: {
                    Label("About Samsung Remote", systemImage: "info.circle")
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DeveloperCreditView: View {
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "tv")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Samsung Remote")
                .font(.title2.weight(.semibold))
            Text("A focused remote for Samsung TVs, made by shipitandrei.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("Built with SwiftUI and the Samsung TV remote protocol.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    func holdable(_ command: RemoteCommand, remote: RemoteStore) -> some View {
        onLongPressGesture(minimumDuration: 0.25, maximumDistance: 30, pressing: { isPressing in
            if isPressing {
                if UserDefaults.standard.bool(forKey: "hapticsEnabled") || UserDefaults.standard.object(forKey: "hapticsEnabled") == nil {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                remote.begin(command)
            } else {
                remote.end(command)
            }
        }, perform: {})
    }

    func glassCircle() -> some View {
        glassEffect(.regular.tint(.black.opacity(0.16)).interactive(), in: Circle())
    }
    func glassCapsule() -> some View {
        glassEffect(.regular.tint(.black.opacity(0.16)).interactive(), in: Capsule())
    }
}
