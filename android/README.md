# LenoMusic for Android

原生 Kotlin / Jetpack Compose 的 Android 客户端，与桌面 LenoMusic 共享“多音源工具 + 可更新音源模块”的产品理念。界面采用 Material 3，支持动态取色、OLED 纯黑、边播边下、歌词、下载归档、本机曲库与可安装音源插件。

## 功能

- 多音源并发检索与去重，搜索缓存、按需直链解析、后台预取与请求合并。
- 结果卡片展示封面、歌手、专辑、真实可用音质与来源。
- Media3 后台播放、通知栏/锁屏会话、随机/循环、同步歌词与逐字歌词。
- 智能去重、匹配评分、歌单文本批量匹配、文件/目录命名模板。
- 设置聚焦外观、音质与歌词；低频技术选项收口到高级设置。
- 原生插件宿主：从随包加密资产、HTTPS 或系统文件选择器安装 .lmp 音源模块，同 id 热更新并在下次启动继续生效。

## 加密音源资产

本提交只公开宿主与**已加密的音源资产**：

~~~text
app/src/main/assets/plugins/*.lmp
~~~

这些文件是经过认证加密的 DEX 模块包，由宿主的 plugin-bundle 解密后通过 InMemoryDexClassLoader 在内存加载。**音源实现的原始源码、测试、协议说明、凭据与探测脚本不在本仓库中。**

- source-plugin-api：与 Android 无关的稳定插件 ABI（搜索、按需解析、可选歌词）。
- plugin-bundle：LMAPLG01 容器、AES-256-GCM 认证、头部/DEX 完整性校验与资源上限。
- app：插件宿主、并发搜索/缓存、播放与下载链路、Compose UI；内置少量公开预览与本地曲库能力。

### 边界说明

加密资产用于模块封装、降低随手篡改风险，并不是 DRM。客户端需要内嵌解密材料，因此不能把“已加密”理解为对确定逆向者不可见，也不构成对任何第三方内容或接口的授权。导入的 .lmp 会以宿主应用权限执行，应只安装可信来源的模块。音乐平台可用性、账号/VIP/地区限制与内容版权由各自权利人决定；请遵守服务条款，仅用于合法试听、学习与已购内容备份。

## 构建

要求：JDK 17、Android SDK Platform 35、build-tools（含 D8）。Gradle 8.11.1、Android Gradle Plugin 8.7.3。

~~~powershell
# PowerShell
./gradlew :plugin-bundle:test :app:assembleDebug

# 或使用本机安装的 Gradle 8.11.1
gradle :plugin-bundle:test :app:assembleDebug
~~~

APK 输出：app/build/outputs/apk/debug/app-debug.apk。Release 构建启用 R8 与资源压缩；发布时请使用维护者自己的签名配置。

## 模块结构

~~~text
android/
├── app/                  Android 客户端、媒体播放、Compose UI、宿主与加密资产
├── source-plugin-api/    音源插件 ABI v1
├── plugin-bundle/        LMAPLG01 容器编解码与对抗性测试
└── gradle/               Gradle Wrapper
~~~

## 许可

遵循仓库根目录的 Apache-2.0 许可，致敬上游 LenoMusic 及其公开生态。Android 客户端与加密资产生成流程由贡献者独立维护；第三方平台名称与商标归各自权利人所有。
