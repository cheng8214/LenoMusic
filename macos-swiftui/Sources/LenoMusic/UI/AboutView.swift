import SwiftUI
import AppKit

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("关于 LenoMusic Mac")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("LenoMusic for macOS")
                                .font(.system(size: 20, weight: .bold))
                            Text("v\(AppVersion.current) · 原生 SwiftUI / AppKit / AVFoundation · Apache-2.0")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                    }

                    Divider()

                    Group {
                        Text("功能说明")
                            .font(.system(size: 13, weight: .semibold))
                        Text("基于 cheng8214/LenoMusic v\(AppVersion.current) 制作的纯原生 macOS（Apple Silicon arm64）版本，无需任何外部运行时。完整移植酷我 / 网易云 / 酷狗 / QQ音乐 / 音乐库五音源搜索、全部签名加密算法、Range 分片断点续传并行下载、边下边播、逐字歌词 / 桌面悬浮歌词、下载管理（任务 / 历史 / 已下载）、封面与标签内嵌及菜单栏图标。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider()

                    Group {
                        Text("致谢")
                            .font(.system(size: 13, weight: .semibold))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("· LenoMusic / LenoLang —— 原版项目与设计（cheng8214，Apache-2.0 / MIT）")
                            Text("· 酷我 / 网易云 / QQ音乐 / 酷狗 / 音乐库 公开接口与聚合接口")
                            Text("· 代码与功能贡献：tinystorm（PR #31）、zimocode（PR #21/#27、Issue #18）、yxp1257（PR #26）")
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    }

                    Divider()

                    Group {
                        Text("免责声明")
                            .font(.system(size: 13, weight: .semibold))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("· 本工具仅按用户请求从各平台公开接口获取直链并保存到本地磁盘。")
                            Text("· 不提供内容分发，软件不含任何音频；版权归各平台与权利人所有。")
                            Text("· 请仅用于个人学习、试听与已购内容的备份，并遵守平台服务条款。")
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Link("原版仓库：github.com/cheng8214/LenoMusic", destination: URL(string: "https://github.com/cheng8214/LenoMusic")!)
                        Link("发布页面：github.com/cheng8214/LenoMusic/releases", destination: URL(string: AppVersion.downloadURL)!)
                        Link("LenoLang：github.com/cheng8214/LenoLang", destination: URL(string: "https://github.com/cheng8214/LenoLang")!)
                    }
                    .font(.system(size: 12))
                }
                .padding(20)
            }

            Divider()

            HStack {
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 520, height: 460)
    }
}
