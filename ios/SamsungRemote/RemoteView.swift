import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct RemoteView: View {
    @ObservedObject var remote: RemoteStore
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(RemotePreferences.deviceIcon) private var deviceIcon = "tv"
    @AppStorage(RemotePreferences.trackpadThemeScale) private var trackpadThemeScale = 1.0
    @AppStorage(RemotePreferences.trackpadThemeOffsetX) private var trackpadThemeOffsetX = 0.0
    @AppStorage(RemotePreferences.trackpadThemeOffsetY) private var trackpadThemeOffsetY = 0.0
    @AppStorage(RemotePreferences.trackpadThemeVersion) private var trackpadThemeVersion = 0
    @State private var trackpadThemeImage: UIImage? = TrackpadThemeStore.loadImage()
    @AppStorage(RemotePreferences.wallpaperScale) private var wallpaperScale = 1.0
    @AppStorage(RemotePreferences.wallpaperOffsetX) private var wallpaperOffsetX = 0.0
    @AppStorage(RemotePreferences.wallpaperOffsetY) private var wallpaperOffsetY = 0.0
    @AppStorage(RemotePreferences.wallpaperBlur) private var wallpaperBlur = 0.0
    @AppStorage(RemotePreferences.wallpaperVersion) private var wallpaperVersion = 0
    @AppStorage(RemotePreferences.trackpadOpacity) private var trackpadOpacity = 1.0
    @AppStorage(RemotePreferences.trackpadThemeFollowsOpacity) private var trackpadThemeFollowsOpacity = false
    @AppStorage(RemotePreferences.blurBehindTrackpad) private var blurBehindTrackpad = true
    @AppStorage(RemotePreferences.airMouseFeatureEnabled) private var airMouseFeatureEnabled = false
    @AppStorage(RemotePreferences.airMouseSensitivity) private var airMouseSensitivity = 1.0
    @AppStorage(RemotePreferences.mysteryModeEnabled) private var mysteryModeEnabled = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var airMouse = AirMouseController()
    @State private var airMouseActive = false
    @State private var hasCheckedSavedTV = false
    @State private var wallpaperImage: UIImage? = BackgroundWallpaperStore.loadImage()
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
                if let wallpaperImage {
                    Image(uiImage: wallpaperImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: canvasWidth, height: canvasHeight)
                        .scaleEffect(max(1.0, wallpaperScale))
                        .offset(x: wallpaperOffsetX * scale, y: wallpaperOffsetY * scale)
                        .blur(radius: wallpaperBlur)
                        .clipped()
                        .ignoresSafeArea()
                }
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
                .blur(radius: mysteryModeEnabled ? 18 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                if trayOpen {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .zIndex(10)
                        .transition(.opacity)
                        .onTapGesture {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                trayOpen = false
                            }
                        }
                    secondaryTray
                        .zIndex(11)
                        .transition(.scale(scale: 0.92, anchor: .bottom).combined(with: .opacity))
                        .padding(.bottom, (73 + 228 + 70) * scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: trayOpen)
            .frame(width: canvasWidth, height: canvasHeight)
            .ignoresSafeArea(.all)
        }
        .statusBarHidden(true)
        .sheet(isPresented: Binding(get: { hasCheckedSavedTV && remote.selectedTelevision == nil }, set: { _ in })) {
            TVPicker(remote: remote)
        }
        .sheet(isPresented: $keyboardOpen) {
            KeyboardInputView(remote: remote)
                .presentationDetents([.height(130)])
                .presentationDragIndicator(.visible)
        }
        .task {
            await remote.connectToSavedTelevisionIfPossible()
            hasCheckedSavedTV = true
        }
        .onAppear {
            airMouse.configure(
                sensitivity: airMouseSensitivity,
                onMove: { dx, dy in
                    remote.moveCursor(dx: dx, dy: dy)
                },
                onDpadBegin: { command in
                    if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    remote.begin(command)
                },
                onDpadEnd: { command in
                    remote.end(command)
                }
            )
        }
        .onChange(of: airMouseSensitivity) { _, value in
            airMouse.updateSensitivity(value)
        }
        .onChange(of: airMouseFeatureEnabled) { _, enabled in
            if !enabled && airMouseActive {
                airMouseActive = false
                airMouse.stop()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard airMouseActive else { return }
            if phase == .active {
                airMouse.resume()
            } else {
                airMouse.pause()
            }
        }
        .onDisappear {
            airMouse.stop()
        }
    }

    private func header(scale: CGFloat) -> some View {
        HStack(spacing: 25 * scale) {
            Image(systemName: "speaker.slash").font(.system(size: 36 * scale, weight: .regular)).frame(width: 89 * scale, height: 87 * scale).topRemotePlastic(Circle()).contentShape(Circle()).holdable(.mute, remote: remote).accessibilityLabel("Mute").accessibilityAddTraits(.isButton).accessibilityAction { press(.mute) }
            Button { remote.disconnect(); remote.selectedTelevision = nil } label: {
                    HStack(spacing: 11 * scale) {
                        if remote.selectedTelevision != nil && !deviceIcon.isEmpty {
                            Image(systemName: deviceIcon).font(.system(size: 28 * scale, weight: .regular))
                        }
                        Text(remote.selectedTelevision?.name ?? "Choose a TV").font(.system(size: 31 * scale, weight: .semibold)).foregroundStyle(.white)
                        Image(systemName: "chevron.right").font(.system(size: 28 * scale, weight: .regular))
                    }
                    .frame(width: 313 * scale, height: 87 * scale).topRemotePlastic(Capsule())
            }.buttonStyle(.plain)
            Image(systemName: "power").font(.system(size: 38 * scale, weight: .regular)).frame(width: 89 * scale, height: 87 * scale).topRemotePlastic(Circle()).contentShape(Circle()).holdable(.power, remote: remote).accessibilityLabel("Power").accessibilityAddTraits(.isButton).accessibilityAction { press(.power) }
        }
        .foregroundStyle(Color.white.opacity(0.56))
    }

    private func touchpad(scale: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 73 * scale, style: .continuous)
        return shape
            .fill(Color.clear)
            .background {
                if blurBehindTrackpad {
                    shape.fill(.ultraThinMaterial)
                        .opacity(trackpadOpacity)
                }
            }
            .overlay {
                shape.fill(Color(red: 0.105, green: 0.105, blue: 0.115).opacity(trackpadOpacity))
            }
            .overlay {
                if let themeImage = trackpadThemeImage {
                    Image(uiImage: themeImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 539 * scale, height: 728 * scale)
                        .scaleEffect(trackpadThemeScale)
                        .offset(x: trackpadThemeOffsetX * scale, y: trackpadThemeOffsetY * scale)
                        .opacity(trackpadThemeFollowsOpacity ? trackpadOpacity : 1.0)
                }
            }
            .clipShape(shape)
            .overlay {
                if remote.state == .searching {
                    VStack(spacing: 20 * scale) { ProgressView().tint(.gray).scaleEffect(1.25); Text("SEARCHING...").font(.system(size: 25 * scale, weight: .semibold)).foregroundStyle(.secondary) }
                }
            }
            .onChange(of: trackpadThemeVersion) { _, _ in
                trackpadThemeImage = TrackpadThemeStore.loadImage()
            }
            .onChange(of: wallpaperVersion) { _, _ in
                wallpaperImage = BackgroundWallpaperStore.loadImage()
            }
            .overlay {
                if airMouseFeatureEnabled && airMouseActive {
                    Image(systemName: "cursorarrow.motionlines")
                        .font(.system(size: 160 * scale, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.35))
                        .allowsHitTesting(false)
                    AirMouseTouchOverlay(
                        onLeftClick: {
                            if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                            remote.send(.select)
                        },
                        onRightClick: {
                            if hapticsEnabled { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                            remote.mouseClick(right: true)
                        },
                        onScroll: { dx, dy in
                            remote.scrollWheel(dx: dx, dy: dy)
                        },
                        onHoldStart: {
                            if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                            remote.begin(.select)
                        },
                        onHoldEnd: {
                            remote.end(.select)
                        }
                    )
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 12 * scale) {
                            Button {
                                if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                                airMouse.recenter()
                            } label: {
                                Image(systemName: "scope")
                                    .font(.system(size: 28 * scale, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.95))
                                    .frame(width: 64 * scale, height: 64 * scale)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Re-center air mouse")
                            Button {
                                if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                                airMouse.toggleDpadMode()
                            } label: {
                                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                    .font(.system(size: 26 * scale, weight: .medium))
                                    .foregroundStyle(airMouse.dpadMode ? Color.black : Color.white.opacity(0.95))
                                    .frame(width: 64 * scale, height: 64 * scale)
                                    .background(Circle().fill(airMouse.dpadMode ? Color.white : Color.black.opacity(0.5)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(airMouse.dpadMode ? "Disable gyro D-pad mode" : "Enable gyro D-pad mode")
                        }
                        .padding(24 * scale)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8), value: airMouseActive)
            .contentShape(shape)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                if touchStart == nil {
                    touchStart = value.startLocation
                    lastSwipeLocation = value.startLocation
                    let x = value.startLocation.x / max(539 * scale, 1)
                    let y = value.startLocation.y / max(728 * scale, 1)
                    let holdCommand: RemoteCommand =
                        y < 0.18 ? .up :
                        y > 0.82 ? .down :
                        x < 0.18 ? .left :
                        x > 0.82 ? .right : .select
                    edgeHoldTask?.cancel()
                    edgeHoldTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled, heldCommand == nil, touchStart != nil else { return }
                        heldCommand = holdCommand
                        if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                        remote.begin(holdCommand)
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
            withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)) {
                trayOpen.toggle()
            }
        } label: {
            HStack(spacing: 7 * scale) {
                Image(systemName: trayOpen ? "xmark" : "keyboard")
                    .font(.system(size: 18 * scale, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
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
        .scaleEffect(trayOpen ? 1.02 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82), value: trayOpen)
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
            if airMouseFeatureEnabled {
                Button {
                    airMouseActive.toggle()
                    if airMouseActive {
                        airMouse.start()
                    } else {
                        airMouse.stop()
                    }
                    trayOpen = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "cursorarrow.motionlines")
                            .font(.system(size: 19, weight: .medium))
                        Text(airMouseActive ? "Exit Air Mouse" : "Air Mouse")
                            .font(.system(size: 16, weight: .medium))
                    }
                    .foregroundStyle(airMouseActive ? Color.black : Color.white.opacity(0.85))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(airMouseActive ? Color.white : Color.white.opacity(0.08)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(airMouseActive ? "Exit Air Mouse" : "Air Mouse")
            }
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
        .transition(.scale(scale: 0.96, anchor: .bottom).combined(with: .opacity))
    }

    private func trayAction(_ icon: String, _ command: RemoteCommand, _ label: String) -> some View { TrayHoldButton(icon: icon, command: command, label: label, remote: remote) }
    private func press(_ command: RemoteCommand) { if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }; remote.send(command) }
}

private struct VolumeRocker: View {
    let scale: CGFloat
    @ObservedObject var remote: RemoteStore
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heldCommand: RemoteCommand?
    @State private var touchStartY: CGFloat?
    @State private var dragOffset: CGFloat = 0
    @State private var thumbOffset: CGFloat = 0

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
        .overlay {
            if heldCommand != nil {
                ZStack {
                    Capsule()
                        .fill(.white.opacity(0.08))
                        .frame(width: width - 12 * scale, height: 82 * scale)
                        .blur(radius: 10 * scale)
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.9), .white.opacity(0.28)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 48 * scale, height: 48 * scale)
                        .shadow(color: .white.opacity(0.35), radius: 12 * scale)
                        .offset(y: thumbOffset)
                }
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            }
        }
        .contentShape(Capsule())
        .offset(y: dragOffset)
        .scaleEffect(heldCommand != nil ? 0.98 : 1.0)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.72), value: heldCommand)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: dragOffset)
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
                    thumbOffset = max(-82 * scale, min(82 * scale, (value.location.y - height / 2) * 0.82))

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
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78)) {
            thumbOffset = 0
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            }
            .navigationTitle("Choose a TV")
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: remote.televisions)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: remote.state)
        }
    }
}

private struct SettingsView: View {
    @ObservedObject var remote: RemoteStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(RemotePreferences.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(RemotePreferences.reconnectOnReturn) private var reconnectOnReturn = true
    @AppStorage(RemotePreferences.liveKeyboard) private var liveKeyboard = true
    @AppStorage(RemotePreferences.airMouseFeatureEnabled) private var airMouseFeatureEnabled = false
    @AppStorage(RemotePreferences.airMouseSensitivity) private var airMouseSensitivity = 1.0
    @AppStorage(RemotePreferences.mysteryModeEnabled) private var mysteryModeEnabled = false
    @AppStorage(RemotePreferences.deviceIcon) private var deviceIcon = "tv"
    @AppStorage(RemotePreferences.trackpadThemeScale) private var trackpadThemeScale = 1.0
    @AppStorage(RemotePreferences.trackpadThemeOffsetX) private var trackpadThemeOffsetX = 0.0
    @AppStorage(RemotePreferences.trackpadThemeOffsetY) private var trackpadThemeOffsetY = 0.0
    @AppStorage(RemotePreferences.trackpadThemeVersion) private var trackpadThemeVersion = 0
    @State private var selectedThemeItem: PhotosPickerItem?
    @State private var themeImage: UIImage? = TrackpadThemeStore.loadImage()
    @State private var showThemeEditor = false
    @AppStorage(RemotePreferences.wallpaperScale) private var wallpaperScale = 1.0
    @AppStorage(RemotePreferences.wallpaperOffsetX) private var wallpaperOffsetX = 0.0
    @AppStorage(RemotePreferences.wallpaperOffsetY) private var wallpaperOffsetY = 0.0
    @AppStorage(RemotePreferences.wallpaperBlur) private var wallpaperBlur = 0.0
    @AppStorage(RemotePreferences.wallpaperVersion) private var wallpaperVersion = 0
    @AppStorage(RemotePreferences.trackpadOpacity) private var trackpadOpacity = 1.0
    @AppStorage(RemotePreferences.trackpadThemeFollowsOpacity) private var trackpadThemeFollowsOpacity = false
    @AppStorage(RemotePreferences.blurBehindTrackpad) private var blurBehindTrackpad = true
    @State private var selectedWallpaperItem: PhotosPickerItem?
    @State private var wallpaperImage: UIImage? = BackgroundWallpaperStore.loadImage()
    @State private var showWallpaperEditor = false
    @State private var showThemeExporter = false
    @State private var showThemeImporter = false
    @State private var showThemeNamePrompt = false
    @State private var exportThemeName = "My Theme"
    @State private var exportDocument: TVThemeDocument?
    @State private var themeAlertMessage: String?
    @State private var showingForgetConfirmation = false

    var body: some View {
        Form {
            Section {
                Toggle("Haptics", isOn: $hapticsEnabled)
                Toggle("Reconnect when returning", isOn: $reconnectOnReturn)
                Toggle("Live keyboard input", isOn: $liveKeyboard)
                Toggle("Air Mouse (experimental)", isOn: $airMouseFeatureEnabled)
                if airMouseFeatureEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Air Mouse sensitivity")
                            Spacer()
                            Text(String(format: "%.1f×", airMouseSensitivity))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $airMouseSensitivity, in: 0.3...2.5)
                    }
                }
                Toggle("??? Mode", isOn: $mysteryModeEnabled)
                Picker("Device icon", selection: $deviceIcon) {
                    ForEach(DeviceIconOption.allCases) { option in
                        if option == .none {
                            Text(option.title).tag(option.rawValue)
                        } else {
                            Label(option.title, systemImage: option.rawValue).tag(option.rawValue)
                        }
                    }
                }
                .pickerStyle(.menu)
            } header: {
                Text("Remote")
            } footer: {
                Text("Text appears on your TV as you type. Press Return when you're done.")
            }
            Section {
                PhotosPicker(selection: $selectedThemeItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 12) {
                        if let themeImage {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(red: 0.105, green: 0.105, blue: 0.115))
                                .overlay {
                                    Image(uiImage: themeImage)
                                        .resizable()
                                        .scaledToFill()
                                }
                                .frame(width: 34, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            Image(systemName: "photo.on.rectangle")
                                .frame(width: 34)
                        }
                        Text(themeImage == nil ? "Import trackpad image" : "Replace trackpad image")
                    }
                }
                if let themeImage {
                    Button {
                        showThemeEditor = true
                    } label: {
                        Label("Position & crop", systemImage: "crop")
                    }
                    Button("Remove trackpad theme", role: .destructive) {
                        TrackpadThemeStore.clear()
                        self.themeImage = nil
                        trackpadThemeScale = 1.0
                        trackpadThemeOffsetX = 0.0
                        trackpadThemeOffsetY = 0.0
                        trackpadThemeVersion += 1
                    }
                }
            } header: {
                Text("Trackpad theme")
            } footer: {
                Text("Layers directly on the trackpad. Transparent PNGs keep the classic gray behind them.")
            }
            .onChange(of: selectedThemeItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        TrackpadThemeStore.saveImage(image)
                        await MainActor.run {
                            self.themeImage = image
                            trackpadThemeScale = 1.0
                            trackpadThemeOffsetX = 0.0
                            trackpadThemeOffsetY = 0.0
                            trackpadThemeVersion += 1
                            selectedThemeItem = nil
                            showThemeEditor = true
                        }
                    }
                }
            }
            .sheet(isPresented: $showThemeEditor) {
                if let themeImage {
                    NavigationStack {
                        TrackpadThemeEditorView(
                            image: themeImage,
                            scale: $trackpadThemeScale,
                            offsetX: $trackpadThemeOffsetX,
                            offsetY: $trackpadThemeOffsetY
                        )
                    }
                }
            }
            Section {
                PhotosPicker(selection: $selectedWallpaperItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 12) {
                        if let wallpaperImage {
                            Image(uiImage: wallpaperImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 34, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            Image(systemName: "photo")
                                .frame(width: 34)
                        }
                        Text(wallpaperImage == nil ? "Import wallpaper" : "Replace wallpaper")
                    }
                }
                if let wallpaperImage {
                    Button {
                        showWallpaperEditor = true
                    } label: {
                        Label("Position & crop", systemImage: "crop")
                    }
                    Button("Remove wallpaper", role: .destructive) {
                        BackgroundWallpaperStore.clear()
                        self.wallpaperImage = nil
                        wallpaperScale = 1.0
                        wallpaperOffsetX = 0.0
                        wallpaperOffsetY = 0.0
                        wallpaperBlur = 0.0
                        wallpaperVersion += 1
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Wallpaper blur")
                        Spacer()
                        Text("\(Int(wallpaperBlur.rounded()))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $wallpaperBlur, in: 0...40)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Trackpad opacity")
                        Spacer()
                        Text("\(Int((trackpadOpacity * 100).rounded()))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $trackpadOpacity, in: 0...1)
                }
                Toggle("Trackpad theme follows opacity", isOn: $trackpadThemeFollowsOpacity)
                Toggle("Blur behind trackpad", isOn: $blurBehindTrackpad)
            } header: {
                Text("Wallpaper")
            } footer: {
                Text("Trackpad opacity only changes the gray trackpad unless you enable the toggle above.")
            }
            .onChange(of: selectedWallpaperItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        BackgroundWallpaperStore.saveImage(image)
                        await MainActor.run {
                            self.wallpaperImage = image
                            wallpaperScale = 1.0
                            wallpaperOffsetX = 0.0
                            wallpaperOffsetY = 0.0
                            wallpaperVersion += 1
                            selectedWallpaperItem = nil
                            showWallpaperEditor = true
                        }
                    }
                }
            }
            .sheet(isPresented: $showWallpaperEditor) {
                if let wallpaperImage {
                    NavigationStack {
                        BackgroundWallpaperEditorView(
                            image: wallpaperImage,
                            scale: $wallpaperScale,
                            offsetX: $wallpaperOffsetX,
                            offsetY: $wallpaperOffsetY,
                            blur: $wallpaperBlur
                        )
                    }
                }
            }
            Section {
                Button {
                    showThemeNamePrompt = true
                } label: {
                    Label("Export theme (.tvthm)", systemImage: "square.and.arrow.up")
                }
                .alert("Theme name", isPresented: $showThemeNamePrompt) {
                    TextField("Theme name", text: $exportThemeName)
                    Button("Export") {
                        let bundle = TVThemeBundle(
                            version: 1,
                            deviceIcon: deviceIcon,
                            trackpadOpacity: trackpadOpacity,
                            trackpadThemeFollowsOpacity: trackpadThemeFollowsOpacity,
                            blurBehindTrackpad: blurBehindTrackpad,
                            trackpadThemeScale: trackpadThemeScale,
                            trackpadThemeOffsetX: trackpadThemeOffsetX,
                            trackpadThemeOffsetY: trackpadThemeOffsetY,
                            trackpadThemePNG: TrackpadThemeStore.loadData(),
                            wallpaperScale: wallpaperScale,
                            wallpaperOffsetX: wallpaperOffsetX,
                            wallpaperOffsetY: wallpaperOffsetY,
                            wallpaperBlur: wallpaperBlur,
                            wallpaperPNG: BackgroundWallpaperStore.loadData()
                        )
                        if let data = try? JSONEncoder().encode(bundle) {
                            exportDocument = TVThemeDocument(data: data)
                            showThemeExporter = true
                        } else {
                            themeAlertMessage = "Couldn't export the current theme."
                        }
                    }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("Choose a file name for your .tvthm theme.")
                }
                Button {
                    showThemeImporter = true
                } label: {
                    Label("Import theme (.tvthm)", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Theme file")
            } footer: {
                Text("Share or back up your trackpad theme, wallpaper, blur, opacity, and device icon as a .tvthm file.")
            }
            .fileExporter(
                isPresented: $showThemeExporter,
                document: exportDocument,
                contentType: .tvthm,
                defaultFilename: exportFilename
            ) { result in
                if case .failure = result {
                    themeAlertMessage = "Couldn't save the .tvthm file."
                }
                exportDocument = nil
            }
            .fileImporter(
                isPresented: $showThemeImporter,
                allowedContentTypes: [.tvthm, .json, .data]
            ) { result in
                switch result {
                case .success(let url):
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url),
                          let bundle = try? JSONDecoder().decode(TVThemeBundle.self, from: data) else {
                        themeAlertMessage = "That file isn't a valid .tvthm theme."
                        return
                    }
                    deviceIcon = bundle.deviceIcon
                    trackpadOpacity = bundle.trackpadOpacity
                    trackpadThemeFollowsOpacity = bundle.trackpadThemeFollowsOpacity
                    blurBehindTrackpad = bundle.blurBehindTrackpad
                    trackpadThemeScale = bundle.trackpadThemeScale
                    trackpadThemeOffsetX = bundle.trackpadThemeOffsetX
                    trackpadThemeOffsetY = bundle.trackpadThemeOffsetY
                    if let png = bundle.trackpadThemePNG, let img = UIImage(data: png) {
                        TrackpadThemeStore.saveImage(img)
                        self.themeImage = img
                    } else {
                        TrackpadThemeStore.clear()
                        self.themeImage = nil
                    }
                    trackpadThemeVersion += 1

                    wallpaperScale = bundle.wallpaperScale
                    wallpaperOffsetX = bundle.wallpaperOffsetX
                    wallpaperOffsetY = bundle.wallpaperOffsetY
                    wallpaperBlur = bundle.wallpaperBlur
                    if let png = bundle.wallpaperPNG, let img = UIImage(data: png) {
                        BackgroundWallpaperStore.saveImage(img)
                        self.wallpaperImage = img
                    } else {
                        BackgroundWallpaperStore.clear()
                        self.wallpaperImage = nil
                    }
                    wallpaperVersion += 1
                    themeAlertMessage = "Theme imported."
                case .failure:
                    themeAlertMessage = "Couldn't import the selected file."
                }
            }
            .alert("Theme", isPresented: Binding(get: { themeAlertMessage != nil }, set: { if !$0 { themeAlertMessage = nil } })) {
                Button("OK", role: .cancel) { themeAlertMessage = nil }
            } message: {
                Text(themeAlertMessage ?? "")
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
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: airMouseFeatureEnabled)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: themeImage != nil)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: wallpaperImage != nil)
        .confirmationDialog("Forget this TV?", isPresented: $showingForgetConfirmation, titleVisibility: .visible) {
            Button("Forget TV", role: .destructive) { remote.forget(remote.selectedTelevision) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("You'll need to pair with this TV again the next time you connect.")
        }
    }

    private var exportFilename: String {
        let trimmed = exportThemeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "RemoteTVPlus" : trimmed
        let sanitized = base.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return sanitized.lowercased().hasSuffix(".tvthm") ? sanitized : "\(sanitized).tvthm"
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                if let testResult {
                    Text(testResult)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Troubleshooting")
        .navigationBarTitleDisplayMode(.inline)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: testing)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: testResult)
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

private extension UTType {
    static let tvthm = UTType(exportedAs: "com.shipitandrei.remotetvplus.tvthm", conformingTo: .json)
}

private struct TVThemeBundle: Codable {
    let version: Int
    let deviceIcon: String
    let trackpadOpacity: Double
    let trackpadThemeFollowsOpacity: Bool
    let blurBehindTrackpad: Bool
    let trackpadThemeScale: Double
    let trackpadThemeOffsetX: Double
    let trackpadThemeOffsetY: Double
    let trackpadThemePNG: Data?
    let wallpaperScale: Double
    let wallpaperOffsetX: Double
    let wallpaperOffsetY: Double
    let wallpaperBlur: Double
    let wallpaperPNG: Data?
}

private struct TVThemeDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.tvthm, .json, .data] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private enum RemotePreferences {
    static let hapticsEnabled = "hapticsEnabled"
    static let reconnectOnReturn = "reconnectOnReturn"
    static let liveKeyboard = "liveKeyboard"
    static let deviceIcon = "deviceIcon"
    static let trackpadThemeScale = "trackpadThemeScale"
    static let trackpadThemeOffsetX = "trackpadThemeOffsetX"
    static let trackpadThemeOffsetY = "trackpadThemeOffsetY"
    static let trackpadThemeVersion = "trackpadThemeVersion"
    static let wallpaperScale = "wallpaperScale"
    static let wallpaperOffsetX = "wallpaperOffsetX"
    static let wallpaperOffsetY = "wallpaperOffsetY"
    static let wallpaperBlur = "wallpaperBlur"
    static let wallpaperVersion = "wallpaperVersion"
    static let trackpadOpacity = "trackpadOpacity"
    static let trackpadThemeFollowsOpacity = "trackpadThemeFollowsOpacity"
    static let blurBehindTrackpad = "blurBehindTrackpad"
    static let airMouseFeatureEnabled = "airMouseFeatureEnabled"
    static let airMouseSensitivity = "airMouseSensitivity"
    static let mysteryModeEnabled = "mysteryModeEnabled"
}

private struct AirMouseTouchOverlay: UIViewRepresentable {
    let onLeftClick: () -> Void
    let onRightClick: () -> Void
    let onScroll: (Int, Int) -> Void
    let onHoldStart: () -> Void
    let onHoldEnd: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTouchesRequired = 1

        let twoFingerTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerTap))
        twoFingerTap.numberOfTouchesRequired = 2
        singleTap.require(toFail: twoFingerTap)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.2
        longPress.numberOfTouchesRequired = 1

        let twoFingerScroll = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleScroll(_:)))
        twoFingerScroll.minimumNumberOfTouches = 2
        twoFingerScroll.maximumNumberOfTouches = 2
        twoFingerTap.require(toFail: twoFingerScroll)

        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(twoFingerTap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(twoFingerScroll)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onLeftClick = onLeftClick
        context.coordinator.onRightClick = onRightClick
        context.coordinator.onScroll = onScroll
        context.coordinator.onHoldStart = onHoldStart
        context.coordinator.onHoldEnd = onHoldEnd
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onLeftClick: onLeftClick,
            onRightClick: onRightClick,
            onScroll: onScroll,
            onHoldStart: onHoldStart,
            onHoldEnd: onHoldEnd
        )
    }

    final class Coordinator: NSObject {
        var onLeftClick: () -> Void
        var onRightClick: () -> Void
        var onScroll: (Int, Int) -> Void
        var onHoldStart: () -> Void
        var onHoldEnd: () -> Void
        private var lastTranslation: CGPoint = .zero

        init(
            onLeftClick: @escaping () -> Void,
            onRightClick: @escaping () -> Void,
            onScroll: @escaping (Int, Int) -> Void,
            onHoldStart: @escaping () -> Void,
            onHoldEnd: @escaping () -> Void
        ) {
            self.onLeftClick = onLeftClick
            self.onRightClick = onRightClick
            self.onScroll = onScroll
            self.onHoldStart = onHoldStart
            self.onHoldEnd = onHoldEnd
        }

        @objc func handleSingleTap() {
            onLeftClick()
        }

        @objc func handleTwoFingerTap() {
            onRightClick()
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                onHoldStart()
            case .ended, .cancelled, .failed:
                onHoldEnd()
            default:
                break
            }
        }

        @objc func handleScroll(_ recognizer: UIPanGestureRecognizer) {
            let translation = recognizer.translation(in: recognizer.view)
            switch recognizer.state {
            case .began:
                lastTranslation = translation
            case .changed:
                let dx = Int((translation.x - lastTranslation.x).rounded())
                let dy = Int((translation.y - lastTranslation.y).rounded())
                if dx != 0 || dy != 0 {
                    lastTranslation = translation
                    onScroll(dx, dy)
                }
            default:
                lastTranslation = .zero
            }
        }
    }
}

private enum BackgroundWallpaperStore {
    private static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("background-wallpaper.png")
    }

    static func loadData() -> Data? {
        try? Data(contentsOf: fileURL)
    }

    static func loadImage() -> UIImage? {
        guard let data = loadData() else { return nil }
        return UIImage(data: data)
    }

    static func saveImage(_ image: UIImage) {
        if let data = image.pngData() {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

private struct BackgroundWallpaperEditorView: View {
    let image: UIImage
    @Binding var scale: Double
    @Binding var offsetX: Double
    @Binding var offsetY: Double
    @Binding var blur: Double
    @Environment(\.dismiss) private var dismiss
    @State private var dragStart: CGSize?
    @State private var pinchStartScale: Double?

    private let referenceWidth: CGFloat = 591
    private let referenceHeight: CGFloat = 1280

    var body: some View {
        let previewScale: CGFloat = 0.34
        let previewWidth = referenceWidth * previewScale
        let previewHeight = referenceHeight * previewScale
        let frameShape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        VStack(spacing: 20) {
            frameShape
                .fill(Color.black)
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: previewWidth, height: previewHeight)
                        .scaleEffect(max(1.0, scale))
                        .offset(x: offsetX * previewScale, y: offsetY * previewScale)
                        .blur(radius: blur * previewScale)
                }
                .clipShape(frameShape)
                .overlay(
                    frameShape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )
                .frame(width: previewWidth, height: previewHeight)
                .contentShape(frameShape)
                .gesture(
                    SimultaneousGesture(
                        DragGesture()
                            .onChanged { value in
                                if dragStart == nil {
                                    dragStart = CGSize(width: offsetX, height: offsetY)
                                }
                                let start = dragStart ?? .zero
                                offsetX = Double(start.width + value.translation.width / previewScale)
                                offsetY = Double(start.height + value.translation.height / previewScale)
                            }
                            .onEnded { _ in dragStart = nil },
                        MagnificationGesture()
                            .onChanged { value in
                                if pinchStartScale == nil {
                                    pinchStartScale = scale
                                }
                                let base = pinchStartScale ?? scale
                                scale = max(1.0, min(4.0, base * Double(value)))
                            }
                            .onEnded { _ in pinchStartScale = nil }
                    )
                )

            VStack(spacing: 12) {
                HStack {
                    Text("Zoom")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f×", max(1.0, scale)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $scale, in: 1.0...4.0)

                HStack {
                    Text("Blur")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(blur.rounded()))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $blur, in: 0...40)
            }
            .padding(.horizontal, 28)

            Text("Drag to move · Pinch or slide to zoom")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button("Reset position") {
                withAnimation(.easeOut(duration: 0.18)) {
                    scale = 1.0
                    offsetX = 0.0
                    offsetY = 0.0
                }
            }
            .buttonStyle(.glass)

            Spacer()
        }
        .padding(.top, 20)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Wallpaper")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}

private enum TrackpadThemeStore {
    private static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("trackpad-theme.png")
    }

    static func loadData() -> Data? {
        try? Data(contentsOf: fileURL)
    }

    static func loadImage() -> UIImage? {
        guard let data = loadData() else { return nil }
        return UIImage(data: data)
    }

    static func saveImage(_ image: UIImage) {
        if let pngData = image.pngData() {
            try? pngData.write(to: fileURL, options: .atomic)
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

private struct TrackpadThemeEditorView: View {
    let image: UIImage
    @Binding var scale: Double
    @Binding var offsetX: Double
    @Binding var offsetY: Double
    @Environment(\.dismiss) private var dismiss
    @State private var dragStart: CGSize?
    @State private var pinchStartScale: Double?

    private let referenceWidth: CGFloat = 539
    private let referenceHeight: CGFloat = 728
    private let referenceCornerRadius: CGFloat = 73

    var body: some View {
        let previewScale: CGFloat = 0.5
        let previewWidth = referenceWidth * previewScale
        let previewHeight = referenceHeight * previewScale
        let shape = RoundedRectangle(cornerRadius: referenceCornerRadius * previewScale, style: .continuous)

        VStack(spacing: 24) {
            shape
                .fill(Color(red: 0.105, green: 0.105, blue: 0.115))
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: previewWidth, height: previewHeight)
                        .scaleEffect(scale)
                        .offset(x: offsetX * previewScale, y: offsetY * previewScale)
                }
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
                .frame(width: previewWidth, height: previewHeight)
                .contentShape(shape)
                .gesture(
                    SimultaneousGesture(
                        DragGesture()
                            .onChanged { value in
                                if dragStart == nil {
                                    dragStart = CGSize(width: offsetX, height: offsetY)
                                }
                                let start = dragStart ?? .zero
                                offsetX = Double(start.width + value.translation.width / previewScale)
                                offsetY = Double(start.height + value.translation.height / previewScale)
                            }
                            .onEnded { _ in dragStart = nil },
                        MagnificationGesture()
                            .onChanged { value in
                                if pinchStartScale == nil {
                                    pinchStartScale = scale
                                }
                                let base = pinchStartScale ?? scale
                                scale = max(0.5, min(4.0, base * Double(value)))
                            }
                            .onEnded { _ in pinchStartScale = nil }
                    )
                )

            VStack(spacing: 12) {
                HStack {
                    Text("Zoom")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f×", scale))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $scale, in: 0.5...4.0)
            }
            .padding(.horizontal, 28)

            Text("Drag to move · Pinch or slide to zoom")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button("Reset position") {
                withAnimation(.easeOut(duration: 0.18)) {
                    scale = 1.0
                    offsetX = 0.0
                    offsetY = 0.0
                }
            }
            .buttonStyle(.glass)

            Spacer()
        }
        .padding(.top, 24)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Trackpad theme")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}

private enum DeviceIconOption: String, CaseIterable, Identifiable {
    case none = ""
    case tv = "tv"
    case tvFill = "tv.fill"
    case playTV = "play.tv"
    case appleTV = "appletv"
    case appleTVFill = "appletv.fill"
    case appleTVRemote = "appletvremote.gen4"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Nothing"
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
