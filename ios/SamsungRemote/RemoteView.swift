import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var remote: RemoteStore
    @State private var trayOpen = false
    @State private var touchStart: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    header(width: width)
                        .padding(.top, proxy.safeAreaInsets.top + width * 0.085)
                    touchpad(width: width)
                        .padding(.top, width * 0.085)
                        .frame(maxHeight: .infinity)
                    bottomControls(width: width)
                        .padding(.top, width * 0.105)
                        .padding(.bottom, proxy.safeAreaInsets.bottom + width * 0.075)
                }
                .padding(.horizontal, width * 0.043)
            }
        }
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

    private func header(width: CGFloat) -> some View {
        HStack(spacing: width * 0.042) {
            Button { press(.mute) } label: { Image(systemName: "speaker.slash.fill").font(.system(size: width * 0.052)).frame(width: width * 0.15, height: width * 0.15).glassCircle() }.buttonStyle(.plain)
            Button { remote.search() } label: {
                HStack(spacing: width * 0.018) { Text(remote.selectedTelevision?.name ?? "Choose a TV").font(.system(size: width * 0.047, weight: .semibold)); Image(systemName: "chevron.right").font(.system(size: width * 0.042)) }
                    .frame(width: width * 0.53, height: width * 0.15).glassCapsule()
            }.buttonStyle(.plain)
            Button { press(.power) } label: { Image(systemName: "power").font(.system(size: width * 0.055)).frame(width: width * 0.15, height: width * 0.15).glassCircle() }.buttonStyle(.plain)
        }
        .foregroundStyle(.secondary)
    }

    private func touchpad(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: width * 0.12, style: .continuous)
            .fill(Color(red: 0.105, green: 0.105, blue: 0.115))
            .overlay {
                if remote.state == .searching {
                    VStack(spacing: width * 0.025) { ProgressView().tint(.gray).scaleEffect(1.25); Text("SEARCHING...").font(.system(size: width * 0.037, weight: .semibold)).foregroundStyle(.secondary) }
                }
            }
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in if touchStart == nil { touchStart = value.startLocation } }.onEnded { value in
                let start = touchStart ?? value.startLocation
                let dx = value.location.x - start.x
                let dy = value.location.y - start.y
                if max(abs(dx), abs(dy)) < 18 {
                    let x = value.location.x / max(width - width * 0.086, 1)
                    let y = value.location.y / max((width - width * 0.086) * 1.23, 1)
                    press(y < 0.18 ? .up : y > 0.82 ? .down : x < 0.18 ? .left : x > 0.82 ? .right : .select)
                } else { press(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)) }
                touchStart = nil
            })
            .accessibilityLabel("TV touchpad")
            .accessibilityHint("Swipe to navigate or tap to select")
            .frame(maxWidth: .infinity)
    }

    private func bottomControls(width: CGFloat) -> some View {
        HStack(alignment: .center) {
            Button { press(.playPause) } label: { Image(systemName: "playpause.fill").font(.system(size: width * 0.062)).frame(width: width * 0.225, height: width * 0.225).glassCircle() }.buttonStyle(.plain)
            ZStack {
                Button { press(.back) } label: { Image(systemName: "chevron.left").font(.system(size: width * 0.085)).frame(width: width * 0.294, height: width * 0.294).glassCircle() }.buttonStyle(.plain)
                Button("Tray") { trayOpen = true }.font(.system(size: width * 0.032, weight: .semibold)).buttonStyle(.plain).padding(.horizontal, width * 0.035).padding(.vertical, width * 0.018).glassCapsule().offset(y: -width * 0.17).accessibilityHint("Show more remote controls")
            }
            Button { press(.tv) } label: { Image(systemName: "tv").font(.system(size: width * 0.062)).frame(width: width * 0.225, height: width * 0.225).glassCircle() }.buttonStyle(.plain)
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
    func glassCircle() -> some View { background(.regularMaterial, in: Circle()).overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1)).shadow(color: .black.opacity(0.45), radius: 8, y: 5) }
    func glassCapsule() -> some View { background(.regularMaterial, in: Capsule()).overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1)).shadow(color: .black.opacity(0.45), radius: 8, y: 5) }
}
