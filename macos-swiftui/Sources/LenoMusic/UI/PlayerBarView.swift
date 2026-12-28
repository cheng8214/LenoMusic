import SwiftUI
import AppKit
import Combine

@MainActor
private final class PlayerBarUIState: ObservableObject {
    @Published var discRotation: Double = 0
    @Published var isDraggingSeek = false
    @Published var dragRatio: Double = 0
    @Published var seekHover = false
}

struct PlayerBarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var player: AudioPlayer
    @StateObject private var ui = PlayerBarUIState()

    private let spinTimer = Timer.publish(every: 0.033, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 12) {
            // Left: Spinning vinyl disc + Song info
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.25), Color(white: 0.08), Color(white: 0.16), Color(white: 0.05)],
                                center: .center,
                                startRadius: 4,
                                endRadius: 21
                            )
                        )
                        .frame(width: 42, height: 42)
                    if let cover = player.currentCover {
                        Image(nsImage: cover)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 28, height: 28)
                            .clipShape(Circle())
                    } else {
                        Circle()
                            .fill(Color(red: 0.16, green: 0.50, blue: 0.96))
                            .frame(width: 14, height: 14)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 5, height: 5)
                    }
                }
                .rotationEffect(.degrees(ui.discRotation))
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(player.errorMessage.isEmpty ? (player.currentArtist.isEmpty ? "双击歌曲即可边下边播" : player.currentArtist) : player.errorMessage)
                        .font(.system(size: 11))
                        .foregroundColor(player.errorMessage.isEmpty ? .secondary : .red)
                        .lineLimit(1)
                }
                .frame(width: 168, alignment: .leading)
            }

            // Center-Left: Slim interactive seek bar + streaming hint underneath
            VStack(spacing: 3) {
                GeometryReader { geo in
                    let w = max(geo.size.width, 1)
                    let activeRatio = ui.isDraggingSeek ? ui.dragRatio : player.progressRatio
                    let barH: CGFloat = ui.seekHover || ui.isDraggingSeek ? 6 : 4
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.10))
                            .frame(height: barH)

                        if player.isStreaming && player.bufferRatio > 0 {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.28))
                                .frame(width: w * player.bufferRatio, height: barH)
                        }

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.16, green: 0.50, blue: 0.96), Color(red: 0.25, green: 0.68, blue: 0.98)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(0, w * activeRatio), height: barH)

                        if ui.seekHover || ui.isDraggingSeek {
                            Circle()
                                .fill(Color.white)
                                .shadow(color: .black.opacity(0.28), radius: 2)
                                .frame(width: 12, height: 12)
                                .offset(x: max(0, min(w - 12, w * activeRatio - 6)))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onHover { ui.seekHover = $0 }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                ui.isDraggingSeek = true
                                ui.dragRatio = max(0, min(val.location.x / w, 1.0))
                            }
                            .onEnded { val in
                                let finalR = max(0, min(val.location.x / w, 1.0))
                                ui.isDraggingSeek = false
                                player.seek(toRatio: finalR)
                            }
                    )
                }
                .frame(height: 18)

                if !player.streamHintText.isEmpty {
                    HStack {
                        Text(player.streamHintText)
                            .font(.system(size: 10))
                            .foregroundColor(.accentColor)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Time display
            Text("\(Parsing.formatTime(ui.isDraggingSeek ? ui.dragRatio * player.duration : player.position)) / \(Parsing.formatTime(player.duration))")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 92, alignment: .trailing)

            // Transport Controls
            HStack(spacing: 10) {
                Button(action: { player.previous() }) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .help("上一曲")

                Button(action: { player.togglePlayPause() }) {
                    ZStack {
                        Circle()
                            .fill(Color.primary)
                            .frame(width: 34, height: 34)
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(nsColor: .windowBackgroundColor))
                            .offset(x: player.isPlaying ? 0 : 1)
                    }
                }
                .buttonStyle(.plain)
                .help(player.isPlaying ? "暂停" : "播放")

                Button(action: { player.next() }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .help("下一曲")
            }

            // Right Controls: Loop, Volume, Rescan, Lyrics, Queue
            HStack(spacing: 8) {
                Button(action: { player.cycleLoopMode() }) {
                    Image(systemName: player.loopMode.symbolName)
                        .font(.system(size: 13.5))
                        .foregroundColor(player.loopMode == .off ? .secondary : .accentColor)
                }
                .buttonStyle(.plain)
                .help(player.loopMode.displayName)

                HStack(spacing: 4) {
                    Button(action: { player.isMuted.toggle() }) {
                        Image(systemName: player.isMuted || player.volume <= 0.01 ? "speaker.slash.fill" : (player.volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 16)
                    }
                    .buttonStyle(.plain)

                    Slider(value: Binding(
                        get: { player.isMuted ? 0 : player.volume * 100 },
                        set: { v in
                            player.isMuted = false
                            player.volume = v / 100.0
                            player.onStateChanged?()
                        }
                    ), in: 0...100)
                    .frame(width: 72)

                    Text("\(Int((player.isMuted ? 0 : player.volume * 100).rounded()))%")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(width: 32, alignment: .trailing)
                }

                Button("重扫") {
                    player.rescanLocalFolder(dir: appState.settings.effectiveOutDir, order: appState.settings.nameOrderEnum)
                    appState.statusText = "已重新扫描本地目录：\(player.queue.count) 首"
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("重新扫描下载目录里的本地音频文件")

                Button(action: { appState.showLyricPopover.toggle() }) {
                    Text("词")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(appState.showLyricPopover || appState.showDesktopLyrics ? .accentColor : .primary)
                        .frame(width: 24, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(appState.showLyricPopover || appState.showDesktopLyrics ? Color.accentColor.opacity(0.14) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help("打开歌词浮层 / 切换桌面悬浮歌词")
                .popover(isPresented: $appState.showLyricPopover, arrowEdge: .top) {
                    LyricPopoverView(player: player, appState: appState)
                }

                Button(action: { appState.showQueuePopover.toggle() }) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14))
                        .foregroundColor(appState.showQueuePopover ? .accentColor : .primary)
                }
                .buttonStyle(.plain)
                .help("播放队列（\(player.queue.count) 首）")
                .popover(isPresented: $appState.showQueuePopover, arrowEdge: .top) {
                    queuePopoverView
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(height: 60)
        .background(Color(nsColor: .controlBackgroundColor))
        .onReceive(spinTimer) { _ in
            if player.isPlaying && !player.isBuffering {
                ui.discRotation = (ui.discRotation + 1.2).truncatingRemainder(dividingBy: 360)
            }
        }
    }

    private var queuePopoverView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("播放队列（\(player.queue.count) 首）")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("关闭") { appState.showQueuePopover = false }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            if player.queue.isEmpty {
                Text("队列为空")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(player.queue.enumerated()), id: \.element.id) { idx, item in
                        HStack {
                            Image(systemName: idx == player.currentIndex ? "speaker.wave.2.fill" : "music.note")
                                .font(.system(size: 11))
                                .foregroundColor(idx == player.currentIndex ? .accentColor : .secondary)
                                .frame(width: 16)
                            Text(item.label)
                                .font(.system(size: 12, weight: idx == player.currentIndex ? .semibold : .regular))
                                .foregroundColor(idx == player.currentIndex ? .accentColor : .primary)
                                .lineLimit(1)
                            Spacer()
                            if !item.localPath.isEmpty {
                                Text("本地")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(.green)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.green.opacity(0.12)))
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            player.playIndex(idx)
                        }
                        .contextMenu {
                            Button("播放") { player.playIndex(idx) }
                            Button("复制名称") { DownloadManager.copyText(item.label) }
                            if !item.localPath.isEmpty {
                                Button("在 Finder 中显示") { DownloadManager.revealInFinder(item.localPath) }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(width: 340, height: 260)
    }
}
