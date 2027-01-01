package com.lenomusic.android.data

import android.content.Context
import android.os.Environment
import com.lenomusic.android.domain.NameTemplateEngine
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.AudioQuality
import com.lenomusic.android.model.DownloadStatus
import com.lenomusic.android.model.DownloadTask
import com.lenomusic.android.model.Song
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class DownloadManager(private val context: Context) {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val httpClient = OkHttpClient()

    private val _tasks = MutableStateFlow<List<DownloadTask>>(emptyList())
    val tasks: StateFlow<List<DownloadTask>> = _tasks.asStateFlow()

    fun enqueue(song: Song, quality: AudioQuality, settings: AppSettings) {
        val taskId = UUID.randomUUID().toString()
        val initial = DownloadTask(
            id = taskId,
            song = song,
            quality = quality,
            status = DownloadStatus.QUEUED
        )
        _tasks.value = listOf(initial) + _tasks.value

        scope.launch {
            updateTask(taskId) { it.copy(status = DownloadStatus.DOWNLOADING, progress = 0.02f) }
            runCatching {
                val baseDir = File(
                    context.getExternalFilesDir(Environment.DIRECTORY_MUSIC),
                    "LenoMusic"
                )
                val (subFolder, fileName) = NameTemplateEngine.renderRelativePath(
                    song = song,
                    quality = quality,
                    pathTemplate = settings.pathTemplate,
                    nameTemplate = settings.nameTemplate
                )
                val targetDir = if (subFolder.isBlank()) baseDir else File(baseDir, subFolder)
                targetDir.mkdirs()
                val outFile = File(targetDir, fileName)

                val reqBuilder = Request.Builder().url(song.streamUrl)
                song.streamHeaders.forEach { (key, value) ->
                    val safeName = key.isNotBlank() && key.none { it.isWhitespace() || it == ':' || it == '\r' || it == '\n' }
                    val safeValue = value.none { it == '\r' || it == '\n' }
                    if (safeName && safeValue && key.lowercase() !in RESTRICTED_HEADERS) {
                        runCatching { reqBuilder.header(key, value) }
                    }
                }
                val req = reqBuilder.build()
                httpClient.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) error("HTTP ${resp.code}")
                    val body = resp.body ?: error("Empty response body")
                    val totalBytes = body.contentLength()
                    body.byteStream().use { input ->
                        FileOutputStream(outFile).use { output ->
                            val buffer = ByteArray(8192)
                            var downloaded = 0L
                            var read: Int
                            while (input.read(buffer).also { read = it } != -1) {
                                output.write(buffer, 0, read)
                                downloaded += read
                                if (totalBytes > 0) {
                                    val progress = (downloaded.toFloat() / totalBytes.toFloat())
                                        .coerceIn(0f, 1f)
                                    updateTask(taskId) { it.copy(progress = progress) }
                                }
                            }
                        }
                    }
                }

                // Save sidecar .lrc & .lrcx files matching LenoMusic desktop convention
                val stem = outFile.nameWithoutExtension
                if (song.lrcContent.isNotBlank()) {
                    File(targetDir, "$stem.lrc").writeText(song.lrcContent)
                }
                if (settings.enableLrcxKaraoke && song.lrcxContent.isNotBlank()) {
                    File(targetDir, "$stem.lrcx").writeText(song.lrcxContent)
                }

                updateTask(taskId) {
                    it.copy(
                        status = DownloadStatus.COMPLETED,
                        progress = 1f,
                        savedPath = outFile.absolutePath
                    )
                }
            }.onFailure { err ->
                updateTask(taskId) {
                    it.copy(
                        status = DownloadStatus.FAILED,
                        errorMessage = err.message ?: "下载失败"
                    )
                }
            }
        }
    }

    private fun updateTask(id: String, transform: (DownloadTask) -> DownloadTask) {
        _tasks.value = _tasks.value.map { if (it.id == id) transform(it) else it }
    }

    companion object {
        private val RESTRICTED_HEADERS = setOf("host", "content-length", "connection", "transfer-encoding")
    }
}
