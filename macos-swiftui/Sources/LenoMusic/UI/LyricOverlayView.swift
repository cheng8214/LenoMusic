import SwiftUI
import AppKit

// MARK: - Karaoke Lyric Line Text

struct KaraokeLyricLineView: View {
    let line: LrcLine
    let currentTime: Double
    let nextLineTime: Double
    let isCurrent: Bool
    let fontSize: CGFloat
    let activeColor: Color
    let inactiveColor: Color

    var body: some View {
        if isCurrent && line.time >= 0 {
            let sungCount = LrcParser.wordSungCount(line: line, at: currentTime, nextLineTime: nextLineTime)
            let chars = Array(line.text)
            let whole = max(0, min(Int(sungCount), chars.count))
            let sung = String(chars[0..<whole])
            let rest = String(chars[whole..<chars.count])
            (Text(sung).foregroundColor(activeColor).fontWeight(.semibold)
             + Text(rest).foregroundColor(inactiveColor.opacity(0.85)).fontWeight(.medium))
                .font(.system(size: fontSize))
                .multilineTextAlignment(.center)
                .lineLimit(3)
        } else {
            Text(line.text)
                .font(.system(size: fontSize, weight: isCurrent ? .semibold : .regular))
                .foregroundColor(inactiveColor)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
    }
}

// MARK: - In-Window Lyric Popover

struct LyricPopoverView: View {
    @ObservedObject var player: AudioPlayer
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.currentTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if !player.currentArtist.isEmpty {
                        Text(player.currentArtist)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                // Time offset buttons
                HStack(spacing: 2) {
                    Button("-0.5s") { player.lyricShift -= 0.5 }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)
                    if abs(player.lyricShift) > 0.05 {
                        Text(String(format: "%+.1fs", player.lyricShift))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.accentColor)
                    }
                    Button("+0.5s") { player.lyricShift += 0.5 }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)
                }
                Button(action: { appState.showDesktopLyrics.toggle() }) {
                    Label(appState.showDesktopLyrics ? "收起桌面词" : "桌面悬浮词", systemImage: "macwindow.on.rectangle")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()

            if player.lyricDoc.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text("暂无歌词")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    if player.currentItem != nil && player.currentItem?.song.src != "local" {
                        Button("立即下载歌词") {
                            player.fetchCurrentLyricNow()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if !player.lyricStageText.isEmpty {
                                Text(player.lyricStageText)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.accentColor)
                                    .padding(.top, 8)
                            }
                            ForEach(player.lyricDoc.lines) { line in
                                let isCur = line.id == player.currentLyricIndex
                                let nextT = (line.id + 1 < player.lyricDoc.lines.count)
                                    ? player.lyricDoc.lines[line.id + 1].time
                                    : (player.duration > 0 ? player.duration : line.time + 4.0)
                                let dist = abs(line.id - max(player.currentLyricIndex, 0))
                                let opacity: Double = player.lyricDoc.untimed ? 0.85 : (isCur ? 1.0 : max(0.35, 1.0 - Double(dist) * 0.16))
                                let size: CGFloat = player.lyricDoc.untimed ? 13 : (isCur ? 17 : (dist == 1 ? 14 : 12.5))

                                KaraokeLyricLineView(
                                    line: line,
                                    currentTime: player.position - player.lyricShift,
                                    nextLineTime: nextT,
                                    isCurrent: isCur,
                                    fontSize: size,
                                    activeColor: Color(nsColor: .systemBlue),
                                    inactiveColor: isCur ? .primary : Color.primary.opacity(opacity)
                                )
                                .padding(.horizontal, 14)
                                .padding(.vertical, isCur ? 6 : 2)
                                .frame(maxWidth: .infinity)
                                .background(
                                    isCur ? RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.08)) : nil
                                )
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    if line.time >= 0 {
                                        player.seek(toTime: line.time + player.lyricShift)
                                    }
                                }
                                .id(line.id)
                            }
                        }
                        .padding(.vertical, 20)
                        .padding(.horizontal, 8)
                    }
                    .onChange(of: player.currentLyricIndex) { newIdx in
                        if newIdx >= 0 && !player.lyricDoc.untimed {
                            withAnimation(.easeInOut(duration: 0.28)) {
                                proxy.scrollTo(newIdx, anchor: .center)
                            }
                        }
                    }
                }
                if !player.lyricDoc.untimed {
                    HStack {
                        Text("双击任意一行歌词可跳转到该句播放")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
                }
            }
        }
        .frame(width: 440, height: 320)
    }
}

// MARK: - Native Floating Desktop Lyrics NSPanel

@MainActor
private final class DesktopLyricUIState: ObservableObject {
    @Published var isHovering = false
}

struct DesktopLyricView: View {
    @ObservedObject var player: AudioPlayer
    let onClose: () -> Void
    @StateObject private var ui = DesktopLyricUIState()

    var currentLine: LrcLine? {
        guard player.lyricDoc.lines.indices.contains(player.currentLyricIndex) else { return nil }
        return player.lyricDoc.lines[player.currentLyricIndex]
    }

    var nextLine: LrcLine? {
        let nextIdx = player.currentLyricIndex + 1
        guard !player.lyricDoc.untimed, player.lyricDoc.lines.indices.contains(nextIdx) else { return nil }
        return player.lyricDoc.lines[nextIdx]
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(ui.isHovering ? 0.45 : 0.18), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)

            VStack(spacing: 4) {
                if let cur = currentLine {
                    let nextT = nextLine?.time ?? (player.duration > 0 ? player.duration : cur.time + 4)
                    KaraokeLyricLineView(
                        line: cur,
                        currentTime: player.position - player.lyricShift,
                        nextLineTime: nextT,
                        isCurrent: true,
                        fontSize: 22,
                        activeColor: Color(red: 0.16, green: 0.50, blue: 0.96),
                        inactiveColor: Color.primary.opacity(0.9)
                    )
                    .onTapGesture(count: 2) {
                        if cur.time >= 0 { player.seek(toTime: cur.time) }
                    }
                    if let nxt = nextLine {
                        Text(nxt.text)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                } else if !player.lyricStageText.isEmpty {
                    Text("\(player.currentTitle)  ·  \(player.lyricStageText)")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.accentColor)
                } else {
                    Text(player.currentTitle == "未播放" ? "LenoMusic · 桌面歌词" : "\(player.currentTitle) - \(player.currentArtist)")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.primary.opacity(0.85))
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 10)

            if ui.isHovering {
                HStack(spacing: 6) {
                    Button(action: { player.previous() }) {
                        Image(systemName: "backward.fill").font(.system(size: 11))
                    }.buttonStyle(.plain)
                    Button(action: { player.togglePlayPause() }) {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 12))
                    }.buttonStyle(.plain)
                    Button(action: { player.next() }) {
                        Image(systemName: "forward.fill").font(.system(size: 11))
                    }.buttonStyle(.plain)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(width: 640, height: 84)
        .onHover { ui.isHovering = $0 }
    }
}

@MainActor
final class DesktopLyricPanelController {
    static let shared = DesktopLyricPanelController()
    private var panel: NSPanel?

    func show(player: AudioPlayer) {
        if let p = panel {
            p.orderFrontRegardless()
            return
        }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 84),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        if let screen = NSScreen.main?.visibleFrame {
            let x = screen.midX - 320
            let y = screen.minY + 42
            p.setFrameOrigin(NSPoint(x: x, y: y))
        }

        let host = NSHostingView(rootView: DesktopLyricView(player: player, onClose: { [weak self] in
            self?.hide()
        }))
        p.contentView = host
        p.orderFrontRegardless()
        self.panel = p
    }

    func hide() {
        panel?.orderOut(nil)
    }
}
