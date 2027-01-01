package com.lenomusic.android.plugin

import android.content.Context
import com.lenomusic.plugin.api.MusicSourcePlugin
import com.lenomusic.plugin.api.SOURCE_PLUGIN_API_VERSION
import com.lenomusic.plugin.bundle.DecodedPluginBundle
import com.lenomusic.plugin.bundle.PluginBundleCodec
import com.lenomusic.plugin.bundle.PluginBundleException
import com.lenomusic.plugin.bundle.PluginBundleHeader
import dalvik.system.InMemoryDexClassLoader
import java.io.File
import java.nio.ByteBuffer

data class LoadedSourcePlugin(
    val header: PluginBundleHeader,
    val plugin: MusicSourcePlugin,
    val origin: String,
    val installedAtMs: Long = System.currentTimeMillis(),
)

/**
 * Android-only host for LMAPLG01 bundles. No plugin class is referenced by the app at compile
 * time: the host verifies AES-GCM, validates the header, instantiates the entry point through
 * InMemoryDexClassLoader and exposes only the parent-loaded MusicSourcePlugin interface.
 */
class AndroidSourcePluginHost(private val context: Context) {

    private val lock = Any()
    private val loaded = LinkedHashMap<String, LoadedSourcePlugin>()

    private val userPluginDir: File
        get() = File(context.filesDir, "source_plugins").also { it.mkdirs() }

    /** Loads bundled assets first, then user-installed files so a user update can override an asset. */
    fun loadAll(): List<String> {
        val warnings = mutableListOf<String>()
        val bundled: List<String> = runCatching {
            context.assets.list(ASSET_DIR)?.sorted().orEmpty()
        }.getOrDefault(emptyList())
        for (name in bundled.filter { it.endsWith(".lmp", ignoreCase = true) }) {
            runCatching {
                val bytes = context.assets.open("$ASSET_DIR/$name").use { it.readBytes() }
                loadAndRegister(bytes, origin = "bundled")
            }.onFailure { warnings += "内置插件 $name 加载失败：${it.userMessage()}" }
        }
        val persisted = userPluginDir.listFiles { file -> file.isFile && file.name.endsWith(".lmp", true) }
            ?.sortedBy { it.name } ?: emptyList()
        for (file in persisted) {
            runCatching {
                loadAndRegister(file.readBytes(), origin = "user")
            }.onFailure { warnings += "已安装插件 ${file.name} 加载失败：${it.userMessage()}" }
        }
        return warnings
    }

    fun snapshot(): List<LoadedSourcePlugin> = synchronized(lock) { loaded.values.toList() }

    fun find(id: String): LoadedSourcePlugin? = synchronized(lock) { loaded[id] }

    /**
     * Validates and loads a bundle, then persists it under filesDir/source_plugins for next launch.
     * Existing instance with same id is closed and replaced atomically (hot update).
     */
    fun installUserBundle(bytes: ByteArray): LoadedSourcePlugin {
        val installed = loadAndRegister(bytes, origin = "user")
        val dir = userPluginDir
        val target = File(dir, "${installed.header.id}.lmp")
        val temp = File(dir, "${installed.header.id}.lmp.tmp")
        temp.writeBytes(bytes)
        if (!temp.renameTo(target)) {
            target.delete()
            if (!temp.renameTo(target)) {
                temp.delete()
                throw PluginBundleException("无法保存插件包")
            }
        }
        return installed
    }

    private fun loadAndRegister(bytes: ByteArray, origin: String): LoadedSourcePlugin {
        val bundle = PluginBundleCodec.decode(bytes)
        val plugin = instantiate(bundle)
        val manifest = plugin.manifest()
        if (manifest.id != bundle.header.id) {
            plugin.close()
            throw PluginBundleException("manifest id 与容器头不一致")
        }
        if (manifest.apiVersion != SOURCE_PLUGIN_API_VERSION) {
            plugin.close()
            throw PluginBundleException("插件 ABI ${manifest.apiVersion} 与宿主 $SOURCE_PLUGIN_API_VERSION 不兼容")
        }
        if (manifest.version != bundle.header.version) {
            plugin.close()
            throw PluginBundleException("manifest version 与容器头不一致")
        }
        val entry = LoadedSourcePlugin(bundle.header.copy(description = manifest.description.ifBlank { bundle.header.description }), plugin, origin)
        synchronized(lock) {
            loaded.remove(entry.header.id)?.let { old -> runCatching { old.plugin.close() } }
            loaded[entry.header.id] = entry
        }
        return entry
    }

    private fun instantiate(bundle: DecodedPluginBundle): MusicSourcePlugin {
        val header = bundle.header
        return try {
            val loader = InMemoryDexClassLoader(ByteBuffer.wrap(bundle.dexBytes), MusicSourcePlugin::class.java.classLoader)
            val cls = loader.loadClass(header.entryClass)
            val instance = cls.getDeclaredConstructor().newInstance()
            instance as? MusicSourcePlugin
                ?: throw PluginBundleException("入口类未实现 MusicSourcePlugin")
        } catch (e: PluginBundleException) {
            throw e
        } catch (e: Throwable) {
            throw PluginBundleException("插件实例化失败（ABI/入口类/依赖不匹配）：${e.javaClass.simpleName}: ${e.message.orEmpty()}", e)
        }
    }

    private fun Throwable.userMessage(): String = when (this) {
        is PluginBundleException -> message.orEmpty()
        else -> "${javaClass.simpleName}: ${message.orEmpty()}"
    }

    companion object {
        const val ASSET_DIR = "plugins"
    }
}
