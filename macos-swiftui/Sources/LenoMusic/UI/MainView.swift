import SwiftUI
import AppKit

struct MainView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let info = appState.availableUpdate, !appState.dismissUpdateBanner {
                updateBanner(info)
                Divider()
            }

            // Top controls container
            VStack(spacing: 8) {
                searchBarRow
                sourcesAndOutputRow
                actionRow
                filterRow
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Main Song Table
            songTable
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Busy Progress Line
            if appState.isSearching || appState.isRetryingHidden {
                ProgressView(value: appState.isSearching ? appState.searchProgress : 0.5)
                    .progressViewStyle(.linear)
                    .tint(.green)
                    .frame(height: 3)
            } else {
                Divider()
            }

            // Status Bar
            HStack {
                Text(appState.statusText)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Text("双击 = 播放（可边下边播）· 右键 = 更多")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary.opacity(0.85))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Bottom Player Bar
            PlayerBarView(appState: appState, player: appState.player)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: { appState.showAboutSheet = true }) {
                    Image(systemName: "info.circle")
                }
                .help("关于 LenoMusic")

                Button(action: { appState.showSettingsSheet = true }) {
                    Image(systemName: "gearshape")
                }
                .help("设置")

                Button(action: { appState.openDownloadWindowEmpty() }) {
                    Image(systemName: "arrow.down.to.line")
                }
                .help("下载管理（任务 / 历史 / 已下载）")
            }
        }
        .sheet(isPresented: $appState.showSettingsSheet) {
            SettingsView(appState: appState)
        }
        .sheet(isPresented: $appState.showAboutSheet) {
            AboutView()
        }
    }

    // MARK: - Update Banner

    private func updateBanner(_ info: AppVersion.UpdateInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundColor(.accentColor)
            Text("发现新版本 v\(info.version)（当前 v\(AppVersion.current)）")
                .font(.system(size: 12, weight: .medium))
            if !info.note.isEmpty {
                Text(info.note)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("前往下载") {
                if let url = URL(string: info.url) {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button(action: { appState.dismissUpdateBanner = true }) {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("稍后提醒")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.08))
    }

    // MARK: - Search Row

    private var searchBarRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "music.note")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color(red: 0.25, green: 0.72, blue: 0.35))

            TextField("输入歌名、歌手或专辑，按回车搜索…", text: $appState.keyword)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13 * appState.settings.fontScaleFactor))
                .onChange(of: appState.keyword) { _ in
                    appState.scheduleInstantSearchIfNeeded()
                }
                .onSubmit {
                    appState.performSearch()
                }

            Button(action: { appState.performSearch() }) {
                Text(appState.isSearching ? "搜索中…" : "搜索")
                    .font(.system(size: 13, weight: .medium))
                    .frame(minWidth: 56)
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.isSearching)

            Text("格式")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            Picker("", selection: Binding(
                get: { appState.selectedFormat },
                set: { v in
                    appState.selectedFormat = v
                    appState.settings.fmt = v
                }
            )) {
                Text("全部格式").tag("")
                ForEach(appState.availableFormats, id: \.self) { fmt in
                    Text(fmt).tag(fmt)
                }
            }
            .labelsHidden()
            .frame(width: 96)

            Toggle("显示未找到直链", isOn: $appState.showHidden)
                .font(.system(size: 12))
                .toggleStyle(.checkbox)

            Button("重试隐藏") {
                appState.retryHiddenRows()
            }
            .controlSize(.small)
            .disabled(appState.isSearching || appState.isRetryingHidden || (appState.hiddenNoLink + appState.hiddenTrial == 0))

            HStack(spacing: 4) {
                Text("每源条数")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Stepper(value: Binding(
                    get: { appState.settings.limit },
                    set: { appState.settings.limit = min(max($0, AppSettings.limitMin), AppSettings.limitMax) }
                ), in: AppSettings.limitMin...AppSettings.limitMax) {
                    Text("\(appState.settings.limit)")
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 24, alignment: .trailing)
                }
            }
        }
    }

    // MARK: - Sources & Output Directory Row

    private var sourcesAndOutputRow: some View {
        HStack(spacing: 12) {
            Text("音源:")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            ForEach(MusicSourceID.allCases) { src in
                Toggle(src.displayName, isOn: Binding(
                    get: { appState.isSourceEnabled(src) },
                    set: { appState.setSource(src, enabled: $0) }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 12.5))
                .help(src.descriptionText)
            }

            Spacer()

            Text("输出目录:")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Text(appState.settings.effectiveOutDir)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 260, alignment: .trailing)
                .help(appState.settings.effectiveOutDir)

            Button("选择目录") {
                appState.chooseOutputFolder()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Action Row

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button(action: { appState.downloadChecked() }) {
                Text("下载勾选")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)

            Button(action: { appState.downloadSelected() }) {
                Text("下载选中行")
                    .font(.system(size: 12.5))
            }
            .buttonStyle(.bordered)

            Toggle("同时下载歌词", isOn: Binding(
                get: { appState.settings.lyric },
                set: { appState.settings.lyric = $0 }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 12.5))
            .padding(.horizontal, 4)

            Button("全选") { appState.checkAll() }
                .buttonStyle(.bordered)
                .controlSize(.small)

            Button("全不选") { appState.checkNone() }
                .buttonStyle(.bordered)
                .controlSize(.small)

            Text("已选 \(appState.checkedCount) / \(appState.displayedRows.count) 首 · 合计约 \(appState.checkedTotalBytes > 0 ? Parsing.formatSize(appState.checkedTotalBytes) : "0 B")")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .padding(.leading, 6)

            Spacer()
        }
    }

    // MARK: - Filter Row

    private var filterRow: some View {
        HStack(spacing: 8) {
            Text("筛选")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            TextField("输入歌名 / 歌手 / 专辑…（支持 歌手:周杰伦 / 专辑:叶惠美）", text: $appState.filterText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            Button("清除筛选") {
                appState.filterText = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(appState.filterText.isEmpty)
        }
    }

    // MARK: - Main Song Table

    private var songTable: some View {
        let rows = appState.displayedRows
        let scale = appState.settings.fontScaleFactor

        return Table(rows, selection: $appState.selectedKeys, sortOrder: $appState.sortOrder) {
            TableColumn("") { row in
                Toggle("", isOn: Binding(
                    get: { appState.checkedKeys.contains(row.uniqueKey) },
                    set: { checked in
                        if checked { appState.checkedKeys.insert(row.uniqueKey) }
                        else { appState.checkedKeys.remove(row.uniqueKey) }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
            }
            .width(28)

            TableColumn("歌名", value: \.name) { row in
                HStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.system(size: 11))
                        .foregroundColor(row.isDownloadable ? .green : .secondary)
                    Text(row.name)
                        .font(.system(size: 12.5 * scale))
                        .foregroundColor(row.isDownloadable ? .primary : .secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    appState.playRow(row)
                }
            }
            .width(min: 180, ideal: 260)

            TableColumn("歌手", value: \.artist) { row in
                Text(row.artist)
                    .font(.system(size: 12.5 * scale))
                    .foregroundColor(.primary.opacity(0.9))
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { appState.playRow(row) }
            }
            .width(min: 100, ideal: 150)

            TableColumn("专辑", value: \.album) { row in
                Text(row.album)
                    .font(.system(size: 12 * scale))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { appState.playRow(row) }
            }
            .width(min: 100, ideal: 160)

            TableColumn("时长", value: \.durationSeconds) { row in
                Text(row.durationText)
                    .font(.system(size: 12 * scale, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .width(58)

            TableColumn("格式", value: \.ext) { row in
                Text(row.ext.isEmpty ? "-" : row.ext)
                    .font(.system(size: 11.5 * scale, design: .monospaced))
                    .foregroundColor(row.ext == "flac" ? .blue : .secondary)
            }
            .width(54)

            TableColumn("大小", value: \.bytes) { row in
                Text(row.sizeText.isEmpty ? "无直链" : row.sizeText)
                    .font(.system(size: 12 * scale, design: .monospaced))
                    .foregroundColor(row.hasSize ? .primary : .secondary)
            }
            .width(84)

            TableColumn("来源", value: \.src) { row in
                Text(row.sourceName)
                    .font(.system(size: 11.5 * scale))
                    .foregroundColor(.secondary)
            }
            .width(64)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: String.self) { selection in
            let row = rows.first { selection.contains($0.uniqueKey) }
            if let r = row {
                Button("播放（边下边播）") { appState.playRow(r) }
                Button("下载这一首") { appState.downloadSingle(r) }
                Button("只下载这首的歌词") { appState.downloadLyricOnly([r]) }
                Divider()
                Button("复制歌名 - 歌手") {
                    DownloadManager.copyText(r.displayLabel)
                    appState.statusText = "已复制：\(r.displayLabel)"
                }
                Button("在 Finder 中显示本地文件") { appState.revealSong(r) }
                Button("删除本地文件", role: .destructive) { appState.deleteLocalSong(r) }
                Divider()
            }
            Button("全选") { appState.checkAll() }
            Button("全不选") { appState.checkNone() }
            Button("打开下载目录") { DownloadManager.openFolder(appState.settings.effectiveOutDir) }
        } primaryAction: { selection in
            if let firstKey = selection.first,
               let r = rows.first(where: { $0.uniqueKey == firstKey }) {
                appState.playRow(r)
            }
        }
    }
}
