import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var remote: RemoteStore
    @State private var trayOpen = false
    @State private var touchStart: CGPoint?

    private func press(_ command: RemoteCommand) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        remote.send(command)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                header
                touchpad
            primaryControls
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .safeAreaPadding(.top)
            .safeAreaPadding(.bottom)
        }
        .sheet(isPresented: Binding(get: { remote.selectedTelevision == nil }, set: { _ in })) {
            TVPicker(remote: remote)
        }
        .task { remote.search() }
        .sheet(isPresented: $trayOpen) { secondaryTray.presentationDetents([.height(220)]) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { press(.mute) } label: { Image(systemName: "speaker.slash").remoteCircle() }.buttonStyle(.glass)
            Button { remote.search() } label: { HStack { Text(remote.selectedTelevision?.name ?? "Choose a TV"); Image(systemName: "chevron.right") }.remotePill() }.buttonStyle(.glass)
            Button { press(.power) } label: { Image(systemName: "power").remoteCircle() }.buttonStyle(.glass)
        }
    }

    private var touchpad: some View {
        RoundedRectangle(cornerRadius: 30)
            .fill(Color(red: 0.11, green: 0.11, blue: 0.12))
            .overlay(Text("SWIPE OR TAP").font(.caption2).tracking(1).foregroundStyle(.secondary))
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                if touchStart == nil { touchStart = value.startLocation }
            }.onEnded { value in
                let start = touchStart ?? value.startLocation
                let dx = value.location.x - start.x
                let dy = value.location.y - start.y
                if max(abs(dx), abs(dy)) < 18 {
                    let width = max(value.startLocation.x, 1)
                    let x = value.location.x / width
                    let action: RemoteCommand = x < 0.18 ? .left : x > 0.82 ? .right : .select
                    press(action)
                } else { press(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)) }
                touchStart = nil
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("TV touchpad")
            .accessibilityHint("Swipe to navigate or tap to select")
    }

    private var primaryControls: some View {
        HStack {
            Button { press(.back) } label: { Image(systemName: "chevron.left").remoteCircle(size: 84) }.buttonStyle(.glass)
            ZStack {
                Button { press(.playPause) } label: { Image(systemName: "playpause.fill").remoteCircle(size: 128, primary: true) }.buttonStyle(.glassProminent)
                Button("Tray") { trayOpen = true }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.glass)
                    .offset(y: -76)
                    .accessibilityHint("Show volume, playback, menu, and input controls")
            }
            Button { press(.tv) } label: { Image(systemName: "tv").remoteCircle(size: 84) }.buttonStyle(.glass)
        }
    }

    private var secondaryTray: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                action("line.3.horizontal", .menu); action("backward.fill", .rewind); action("forward.fill", .fastForward)
                action("minus", .volumeDown); action("rectangle.on.rectangle", .input); action("plus", .volumeUp)
            }
        }
        .padding(20)
        .presentationDragIndicator(.visible)
    }

    private func action(_ icon: String, _ command: RemoteCommand) -> some View { Button { press(command) } label: { Image(systemName: icon).frame(minWidth: 44, minHeight: 44) } }
}

private struct TVPicker: View {
    @ObservedObject var remote: RemoteStore
    @State private var manualAddress = ""
    var body: some View {
        NavigationStack {
            List {
                if remote.televisions.isEmpty {
                    Section {
                        Text(remote.state == .searching ? "Searching for Samsung TVs…" : "No TVs found on this network.")
                            .foregroundStyle(.secondary)
                        Button("Search again") { remote.search() }
                    }
                } else {
                    Section("Available TVs") {
                        ForEach(remote.televisions) { tv in
                        Button(tv.name.isEmpty ? "Samsung TV" : tv.name) { Task { await remote.connect(to: tv) } }
                        }
                    }
                }
                Section("Connect by IP") {
                    TextField("TV address, for example 192.168.1.50", text: $manualAddress)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.numbersAndPunctuation)
                    Button("Connect") {
                        let address = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !address.isEmpty else { return }
                        Task { await remote.connect(to: SamsungTV(id: address, name: "Samsung TV", host: address)) }
                    }
                    .disabled(manualAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Choose a TV")
        }
    }
}

private extension View {
    func remoteCircle(size: CGFloat = 64, primary: Bool = false) -> some View { frame(width: size, height: size).contentShape(Circle()) }
    func remotePill() -> some View { padding(.horizontal, 22).frame(height: 64).contentShape(Capsule()) }
}
