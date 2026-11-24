import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var remote: RemoteStore
    @State private var trayOpen = false
    @State private var touchStart: CGPoint?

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
        .task { remote.search() }
    }

    private func header(scale: CGFloat) -> some View {
        HStack(spacing: 25 * scale) {
            Button { press(.mute) } label: { Image(systemName: "speaker.slash.fill").font(.system(size: 32 * scale)).frame(width: 89 * scale, height: 87 * scale).glassCircle() }.buttonStyle(.plain)
            Button { remote.search() } label: {
                    HStack(spacing: 10 * scale) { Text(remote.selectedTelevision?.name ?? "Choose a TV").font(.system(size: 28 * scale, weight: .semibold)); Image(systemName: "chevron.right").font(.system(size: 25 * scale)) }
                    .frame(width: 313 * scale, height: 87 * scale).glassCapsule()
            }.buttonStyle(.plain)
            Button { press(.power) } label: { Image(systemName: "power").font(.system(size: 34 * scale)).frame(width: 89 * scale, height: 87 * scale).glassCircle() }.buttonStyle(.plain)
        }
        .foregroundStyle(.secondary)
    }

    private func touchpad(scale: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 73 * scale, style: .continuous)
            .fill(Color(red: 0.105, green: 0.105, blue: 0.115))
            .overlay {
                if remote.state == .searching {
                    VStack(spacing: 20 * scale) { ProgressView().tint(.gray).scaleEffect(1.25); Text("SEARCHING...").font(.system(size: 25 * scale, weight: .semibold)).foregroundStyle(.secondary) }
                }
            }
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in if touchStart == nil { touchStart = value.startLocation } }.onEnded { value in
                let start = touchStart ?? value.startLocation
                let dx = value.location.x - start.x
                let dy = value.location.y - start.y
                if max(abs(dx), abs(dy)) < 18 {
                    let x = value.location.x / max(539 * scale, 1)
                    let y = value.location.y / max(728 * scale, 1)
                    press(y < 0.18 ? .up : y > 0.82 ? .down : x < 0.18 ? .left : x > 0.82 ? .right : .select)
                } else { press(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)) }
                touchStart = nil
            })
            .accessibilityLabel("TV touchpad")
            .accessibilityHint("Swipe to navigate or tap to select")
            .frame(width: 539 * scale, height: 728 * scale)
    }

    private func bottomControls(scale: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 51 * scale) {
            Button { press(.playPause) } label: { Image(systemName: "playpause.fill").font(.system(size: 36 * scale)).frame(width: 133 * scale, height: 133 * scale).glassCircle() }.buttonStyle(.plain)
            ZStack {
                Button { press(.back) } label: { Image(systemName: "chevron.left").font(.system(size: 52 * scale)).frame(width: 174 * scale, height: 174 * scale).glassCircle() }.buttonStyle(.plain)
                Button("Tray") { trayOpen = true }.font(.system(size: 18 * scale, weight: .semibold)).buttonStyle(.plain).padding(.horizontal, 20 * scale).padding(.vertical, 10 * scale).glassCapsule().offset(y: -128 * scale).accessibilityHint("Show more remote controls")
            }
            Button { press(.tv) } label: { Image(systemName: "tv").font(.system(size: 36 * scale)).frame(width: 133 * scale, height: 133 * scale).glassCircle() }.buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(.secondary)
    }

    private var secondaryTray: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
            trayAction("line.3.horizontal", .menu, "Menu"); trayAction("backward.fill", .rewind, "Rewind"); trayAction("forward.fill", .fastForward, "Fast forward")
            trayAction("minus", .volumeDown, "Volume down"); trayAction("rectangle.on.rectangle", .input, "Input"); trayAction("plus", .volumeUp, "Volume up")
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func trayAction(_ icon: String, _ command: RemoteCommand, _ label: String) -> some View { Button { press(command) } label: { Image(systemName: icon).frame(minWidth: 44, minHeight: 44) }.buttonStyle(.glass).accessibilityLabel(label) }
    private func press(_ command: RemoteCommand) { UIImpactFeedbackGenerator(style: .light).impactOccurred(); remote.send(command) }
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
                    Button("Connect") { let address = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines); guard !address.isEmpty else { return }; Task { await remote.connect(to: SamsungTV(id: address, name: "Samsung TV", host: address)) } }.disabled(manualAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.navigationTitle("Choose a TV")
        }
    }
}

private extension View {
    func glassCircle() -> some View {
        background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.13), .clear, .black.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Circle().stroke(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08), .black.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 10, y: 6)
    }
    func glassCapsule() -> some View {
        background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.13), .clear, .black.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Capsule().stroke(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08), .black.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 10, y: 6)
    }
}
