package sk.zdenoiva.raritio

import android.Manifest
import android.app.ActivityManager
import android.content.ContentResolver
import android.content.Context
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.AssetManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import android.widget.Toast
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

class MainActivity : FlutterActivity() {
    private val backupChannel = "sk.zdenoiva.raritio/backup"
    private val securityChannel = "sk.zdenoiva.raritio/security"
    private val externalBrowserChannel = "sk.zdenoiva.raritio/external"
    private val sfxChannel = "sk.zdenoiva.raritio/sfx"
    private val performanceChannel = "sk.zdenoiva.raritio/performance"
    private val audioChannel = "sk.zdenoiva.raritio/audio"
    private val storagePermissionRequest = 1002
    private var musicEngine: NativeMusicEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            backupChannel,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveBackupToDownloads" -> {
                    val fileName = call.argument<String>("fileName")
                    val content = call.argument<String>("content")
                    val maxBackups = call.argument<Int>("maxBackups") ?: 5

                    if (fileName.isNullOrBlank() || content == null) {
                        result.error("ARG_ERROR", "fileName and content are required", null)
                        return@setMethodCallHandler
                    }
                    val safeFileName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_")

                    try {
                        val path = saveBackupToDownloads(safeFileName, content, maxBackups)
                        result.success(path)
                    } catch (e: Exception) {
                        result.error("BACKUP_ERROR", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            externalBrowserChannel,
        ).setMethodCallHandler { call, result ->
            if (call.method == "openUrl") {
                val url = call.argument<String>("url")
                val uri = url?.let { Uri.parse(it) }
                if (uri == null || uri.scheme != "https" || uri.host.isNullOrBlank()) {
                    result.error("ARG_ERROR", "A valid https URL is required", null)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, uri))
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            securityChannel,
        ).setMethodCallHandler { call, result ->
            if (call.method == "getApkSignerSha256") {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("ARG_ERROR", "path is required", null)
                    return@setMethodCallHandler
                }
                try {
                    result.success(apkSignerSha256(path))
                } catch (e: Exception) {
                    result.error("SIGNATURE_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            performanceChannel,
        ).setMethodCallHandler { call, result ->
            if (call.method == "getDeviceInfo") {
                try {
                    val activityManager =
                        getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                    val memoryInfo = ActivityManager.MemoryInfo()
                    activityManager.getMemoryInfo(memoryInfo)
                    result.success(
                        mapOf(
                            "totalMemBytes" to memoryInfo.totalMem,
                            "isLowRam" to activityManager.isLowRamDevice,
                            "cores" to Runtime.getRuntime().availableProcessors(),
                            "sdkInt" to Build.VERSION.SDK_INT,
                        ),
                    )
                } catch (e: Exception) {
                    result.error("PERF_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            sfxChannel,
        ).setMethodCallHandler { call, result ->
            if (call.method == "playScanSfx") {
                val game = call.argument<String>("game") ?: "pokemon"
                val tier = call.argument<String>("tier") ?: "normal"
                try {
                    playScanSfx(game, tier)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            } else if (call.method == "playNotificationSfx") {
                try {
                    playNotificationSfx()
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }

        val musicChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            audioChannel,
        )
        musicChannel.setMethodCallHandler { call, result ->
            val engine = musicEngine ?: NativeMusicEngine(assets) {
                runOnUiThread {
                    try {
                        musicChannel.invokeMethod("nativeMusicFailed", null)
                    } catch (_: Exception) {
                    }
                }
            }.also { musicEngine = it }
            val args = call.arguments as? Map<*, *> ?: emptyMap<Any?, Any?>()
            when (call.method) {
                "configureMusic" -> {
                    val enabled = when (val value = args["enabled"]) {
                        is Boolean -> value
                        is Number -> value.toInt() != 0
                        else -> true
                    }
                    val theme = args["theme"]?.toString() ?: "classic"
                    val volume = when (val value = args["volume"]) {
                        is Number -> value.toFloat()
                        is String -> value.toFloatOrNull() ?: 0.18f
                        else -> 0.18f
                    }
                    engine.configure(enabled, theme, volume)
                    result.success(true)
                }
                "setMusicPaused" -> {
                    val direct = call.arguments as? Boolean
                    val paused = direct ?: when (val value = args["paused"]) {
                        is Boolean -> value
                        is Number -> value.toInt() != 0
                        else -> false
                    }
                    engine.setPaused(paused)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        musicEngine?.release()
        musicEngine = null
        super.onDestroy()
    }

    private data class SfxNote(val freq: Double, val ms: Int, val amp: Double = 1.0)

    private fun playScanSfx(game: String, tier: String) {
        val notes = scanSfxNotes(game, tier)
        if (notes.isEmpty()) return
        Thread {
            try {
                renderAndPlaySfx(notes)
            } catch (_: Exception) {
            }
        }.start()
    }

    private fun playNotificationSfx() {
        Thread {
            try {
                renderAndPlaySfx(notificationSfxNotes())
            } catch (_: Exception) {
            }
        }.start()
    }

    // Short bright two-tone bell chime for a new in-app notification.
    private fun notificationSfxNotes(): List<SfxNote> = listOf(
        SfxNote(1318.5, 110, 0.72),
        SfxNote(1760.0, 320, 0.66),
    )

    private fun scanSfxNotes(game: String, tier: String): List<SfxNote> {
        val isMtg = game.equals("mtg", ignoreCase = true)
        return when (tier) {
            "high" -> if (isMtg) listOf(
                SfxNote(293.66, 80, 0.95),
                SfxNote(440.0, 80, 0.95),
                SfxNote(587.33, 90, 0.95),
                SfxNote(739.99, 100, 0.9),
                SfxNote(880.0, 180, 0.8),
            ) else listOf(
                SfxNote(783.99, 70, 0.9),
                SfxNote(1046.5, 70, 0.92),
                SfxNote(1318.5, 80, 0.95),
                SfxNote(1568.0, 90, 0.92),
                SfxNote(2093.0, 180, 0.8),
            )
            "medium" -> if (isMtg) listOf(
                SfxNote(392.0, 65, 0.78),
                SfxNote(523.25, 65, 0.78),
                SfxNote(659.25, 120, 0.7),
            ) else listOf(
                SfxNote(880.0, 65, 0.78),
                SfxNote(1174.66, 65, 0.78),
                SfxNote(1568.0, 120, 0.7),
            )
            else -> if (isMtg) listOf(
                SfxNote(440.0, 60, 0.85),
                SfxNote(659.25, 60, 0.8),
                SfxNote(880.0, 115, 0.65),
            ) else listOf(
                SfxNote(783.99, 60, 0.85),
                SfxNote(1046.5, 60, 0.8),
                SfxNote(1318.5, 115, 0.65),
            )
        }
    }

    private fun renderAndPlaySfx(notes: List<SfxNote>) {
        val sampleRate = 44100
        val gapFrames = sampleRate * 10 / 1000
        val total = notes.sumOf { it.ms * sampleRate / 1000 + gapFrames }
        val pcm = ShortArray(total)
        var offset = 0
        for (note in notes) {
            val frames = note.ms * sampleRate / 1000
            val duration = note.ms / 1000.0
            for (i in 0 until frames) {
                if (offset >= pcm.size) break
                val t = i.toDouble() / sampleRate
                val attack = minOf(1.0, t / 0.006)
                val release = minOf(1.0, (duration - t) / 0.014).coerceAtLeast(0.0)
                val env = attack * release * exp(-2.1 * t / duration)
                val wave = sin(2.0 * PI * note.freq * t) +
                    0.22 * sin(2.0 * PI * note.freq * 2.0 * t)
                val value = (wave * env * note.amp * 0.28 * Short.MAX_VALUE).toInt()
                pcm[offset++] = value.coerceIn(-32767, 32767).toShort()
            }
            offset += gapFrames
        }
        val length = minOf(offset, pcm.size)
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(sampleRate)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()
        // Media stream: sonification maps to the system volume, which is
        // muted whenever the phone is in silent/vibrate mode. Media volume is
        // what users actually keep audible for apps.
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val track = AudioTrack.Builder()
            .setAudioAttributes(attrs)
            .setAudioFormat(format)
            .setBufferSizeInBytes(length * 2)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()
        track.write(pcm, 0, length)
        try {
            track.setVolume(1.0f)
        } catch (_: Exception) {
        }
        track.play()
        Thread {
            try {
                Thread.sleep(length * 1000L / sampleRate + 140L)
            } catch (_: InterruptedException) {
            }
            try {
                track.stop()
            } catch (_: Exception) {
            }
            try {
                track.release()
            } catch (_: Exception) {
            }
        }.start()
    }

    private fun apkSignerSha256(path: String): String {
        val packageManager = packageManager
        val archiveInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageArchiveInfo(
                path,
                PackageManager.GET_SIGNING_CERTIFICATES,
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageArchiveInfo(
                path,
                PackageManager.GET_SIGNATURES,
            )
        } ?: throw IllegalStateException("APK sa nepodarilo prečítať.")

        val signatureBytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archiveInfo.signingInfo?.apkContentsSigners?.firstOrNull()?.toByteArray()
        } else {
            @Suppress("DEPRECATION")
            archiveInfo.signatures?.firstOrNull()?.toByteArray()
        } ?: throw IllegalStateException("APK nemá podpis.")

        return MessageDigest.getInstance("SHA-256")
            .digest(signatureBytes)
            .joinToString("") { "%02x".format(it) }
    }

    private fun saveBackupToDownloads(
        fileName: String,
        content: String,
        maxBackups: Int,
    ): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/Raritio"
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Nepodarilo sa vytvoriť súbor v Downloads.")
            try {
                resolver.openOutputStream(uri)?.use { output ->
                    output.write(content.toByteArray(Charsets.UTF_8))
                } ?: throw IllegalStateException("Nepodarilo sa otvoriť súbor v Downloads.")

                val done = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(uri, done, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }

            pruneMediaStoreBackups(resolver, relativePath, maxBackups)
            return "Download/Raritio/$fileName"
        }

        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                storagePermissionRequest,
            )
            Toast.makeText(
                this,
                "Povoľ ukladanie do Downloads a skús zálohu znova.",
                Toast.LENGTH_LONG,
            ).show()
            throw SecurityException("Chýba povolenie na zápis do Downloads.")
        }

        val base = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        val dir = File(base, "Raritio")
        if (!dir.exists() && !dir.mkdirs()) {
            throw IllegalStateException("Nepodarilo sa vytvoriť priečinok Downloads/Raritio.")
        }
        val file = File(dir, fileName)
        file.writeText(content, Charsets.UTF_8)
        pruneFileBackups(dir, maxBackups)
        return "Download/Raritio/$fileName"
    }

    private fun pruneMediaStoreBackups(
        resolver: ContentResolver,
        relativePath: String,
        maxBackups: Int,
    ) {
        val projection = arrayOf(MediaStore.MediaColumns._ID)
        val selection =
            "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ? AND " +
                "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?"
        val args = arrayOf("$relativePath/%", "raritio-zaloha-%")
        val ids = mutableListOf<Long>()

        resolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            args,
            "${MediaStore.MediaColumns.DATE_ADDED} ASC",
        )?.use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            while (cursor.moveToNext()) {
                ids.add(cursor.getLong(idIndex))
            }
        }

        while (ids.size > maxBackups) {
            val id = ids.removeAt(0)
            resolver.delete(
                ContentUris.withAppendedId(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    id,
                ),
                null,
                null,
            )
        }
    }

    private fun pruneFileBackups(dir: File, maxBackups: Int) {
        val files = dir.listFiles { file ->
            file.isFile &&
                file.name.startsWith("raritio-zaloha-") &&
                (file.name.endsWith(".raritio") || file.name.endsWith(".json"))
        }?.sortedBy { it.name }?.toMutableList() ?: return

        while (files.size > maxBackups) {
            files.removeAt(0).delete()
        }
    }
}

/**
 * Gapless theme music player backed by a streaming AudioTrack.
 *
 * AudioTrack never requests audio focus by itself, so Raritio mixes with a
 * podcast or another music app instead of pausing it. The decoded PCM is
 * written continuously and wraps back to sample 0 in the writer thread, so
 * the loop has no gap.
 */
private class NativeMusicEngine(
    private val assets: AssetManager,
    private val onFailure: () -> Unit,
) {
    private val executor = Executors.newSingleThreadExecutor()
    private val lock = Object()
    @Volatile
    private var running = true
    private var enabled = true
    private var paused = false
    private var volume = 0.2f
    private var track: AudioTrack? = null
    private var trackTheme = ""
    private var pcm: ByteArray? = null
    private var pcmPos = 0
    private var frameBytes = 4
    private var generation = 0
    private var failureReported = false

    private val writerThread = Thread { writerLoop() }

    init {
        writerThread.start()
    }

    private fun reportFailure() {
        if (failureReported) return
        failureReported = true
        try {
            onFailure()
        } catch (_: Exception) {
        }
    }

    fun configure(enabled: Boolean, theme: String, volume: Float) {
        executor.execute {
            this.enabled = enabled
            this.volume = volume.coerceIn(0f, 1f)
            val wantedTheme = normalizeTheme(theme)
            synchronized(lock) {
                if (wantedTheme != trackTheme) {
                    releaseTrackLocked()
                    lock.notifyAll()
                    if (this.enabled) loadTrack(wantedTheme)
                }
            }
            syncPlayback()
        }
    }

    fun setPaused(paused: Boolean) {
        executor.execute {
            this.paused = paused
            syncPlayback()
        }
    }

    fun release() {
        running = false
        synchronized(lock) {
            releaseTrackLocked()
            lock.notifyAll()
        }
        writerThread.interrupt()
        try {
            executor.shutdownNow()
        } catch (_: Exception) {
        }
    }

    private fun normalizeTheme(theme: String): String {
        return if (theme in setOf("classic", "poke", "magic", "stone", "glass")) {
            theme
        } else {
            "classic"
        }
    }

    private fun syncPlayback() {
        synchronized(lock) {
            val audioTrack = track ?: return
            try {
                audioTrack.setVolume(volume)
            } catch (_: Exception) {
            }
            try {
                if (enabled && !paused) {
                    if (audioTrack.playState != AudioTrack.PLAYSTATE_PLAYING) {
                        audioTrack.play()
                    }
                } else if (audioTrack.playState == AudioTrack.PLAYSTATE_PLAYING) {
                    audioTrack.pause()
                }
            } catch (_: Exception) {
            }
            lock.notifyAll()
        }
    }

    private fun releaseTrackLocked() {
        val audioTrack = track
        track = null
        pcm = null
        pcmPos = 0
        trackTheme = ""
        generation++
        if (audioTrack != null) {
            try {
                audioTrack.pause()
            } catch (_: Exception) {
            }
            try {
                audioTrack.flush()
            } catch (_: Exception) {
            }
            try {
                audioTrack.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun loadTrack(theme: String) {
        val decoded: DecodedPcm
        try {
            decoded = decodeOgg("flutter_assets/assets/web_assets/audio/$theme.ogg")
        } catch (e: Exception) {
            Log.w("RaritioMusic", "Unable to decode theme $theme", e)
            reportFailure()
            return
        }
        val bytes = decoded.bytes
        val bytesPerFrame = 2 * decoded.channels
        if (decoded.channels !in 1..2 || bytes.size < bytesPerFrame) {
            reportFailure()
            return
        }
        val channelMask = if (decoded.channels == 1) {
            AudioFormat.CHANNEL_OUT_MONO
        } else {
            AudioFormat.CHANNEL_OUT_STEREO
        }
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(decoded.sampleRate)
            .setChannelMask(channelMask)
            .build()
        // USAGE_MEDIA without requesting audio focus: AudioTrack mixes with
        // podcasts and other music apps instead of pausing them.
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
        val minBuffer = AudioTrack.getMinBufferSize(
            decoded.sampleRate,
            channelMask,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val bufferBytes = maxOf(if (minBuffer > 0) minBuffer * 2 else 0, 64 * 1024)
        val audioTrack = try {
            AudioTrack.Builder()
                .setAudioAttributes(attrs)
                .setAudioFormat(format)
                .setBufferSizeInBytes(bufferBytes)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
        } catch (e: Exception) {
            Log.w("RaritioMusic", "AudioTrack create failed for $theme", e)
            reportFailure()
            return
        }
        if (audioTrack.state != AudioTrack.STATE_INITIALIZED) {
            Log.w(
                "RaritioMusic",
                "AudioTrack init failed for $theme: state=${audioTrack.state}, " +
                    "rate=${decoded.sampleRate}, ch=${decoded.channels}",
            )
            audioTrack.release()
            reportFailure()
            return
        }
        synchronized(lock) {
            track = audioTrack
            pcm = bytes
            pcmPos = 0
            frameBytes = bytesPerFrame
            trackTheme = theme
            generation++
            lock.notifyAll()
        }
        Log.i(
            "RaritioMusic",
            "Loaded $theme: ${bytes.size / bytesPerFrame} frames, " +
                "${decoded.sampleRate} Hz, ${decoded.channels} ch (streaming)",
        )
    }

    private fun writerLoop() {
        while (running) {
            var audioTrack: AudioTrack? = null
            var data: ByteArray? = null
            var pos = 0
            var length = 0
            var gen = 0
            var waitForState = false
            synchronized(lock) {
                val currentTrack = track
                val currentPcm = pcm
                if (!enabled || paused || currentTrack == null || currentPcm == null ||
                    currentTrack.playState != AudioTrack.PLAYSTATE_PLAYING
                ) {
                    waitForState = true
                } else {
                    audioTrack = currentTrack
                    data = currentPcm
                    pos = pcmPos
                    gen = generation
                    length = minOf(16 * 1024, currentPcm.size - pos)
                    if (length <= 0) {
                        pos = 0
                        length = minOf(16 * 1024, currentPcm.size)
                    }
                }
            }
            if (waitForState) {
                synchronized(lock) {
                    try {
                        lock.wait(40)
                    } catch (_: InterruptedException) {
                        return
                    }
                }
                continue
            }
            val outputTrack = audioTrack ?: continue
            val buffer = data ?: continue
            val written = try {
                outputTrack.write(buffer, pos, length, AudioTrack.WRITE_NON_BLOCKING)
            } catch (_: Exception) {
                0
            }
            if (written > 0) {
                synchronized(lock) {
                    if (generation == gen && pcm === buffer) {
                        val next = pos + written
                        pcmPos = if (next >= buffer.size) 0 else next
                    }
                }
            } else {
                try {
                    Thread.sleep(5)
                } catch (_: InterruptedException) {
                    return
                }
            }
        }
    }

    private data class DecodedPcm(
        val bytes: ByteArray,
        val sampleRate: Int,
        val channels: Int,
    )

    private fun decodeOgg(assetPath: String): DecodedPcm {
        val extractor = MediaExtractor()
        assets.openFd(assetPath).use { afd ->
            extractor.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
        }
        try {
            var trackIndex = -1
            for (index in 0 until extractor.trackCount) {
                val mime = extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                if (mime != null && mime.startsWith("audio/")) {
                    trackIndex = index
                    break
                }
            }
            if (trackIndex < 0) throw IllegalStateException("No audio track in $assetPath")
            extractor.selectTrack(trackIndex)
            val inputFormat = extractor.getTrackFormat(trackIndex)
            val mime = inputFormat.getString(MediaFormat.KEY_MIME)
                ?: throw IllegalStateException("No MIME type in $assetPath")
            var sampleRate = inputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = inputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT
            val out = ByteArrayOutputStream()
            val codec = MediaCodec.createDecoderByType(mime)
            codec.configure(inputFormat, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            try {
                while (!outputDone) {
                    if (!inputDone) {
                        val inIndex = codec.dequeueInputBuffer(10_000L)
                        if (inIndex >= 0) {
                            val inputBuffer = codec.getInputBuffer(inIndex)
                            if (inputBuffer != null) {
                                val size = extractor.readSampleData(inputBuffer, 0)
                                if (size < 0) {
                                    codec.queueInputBuffer(
                                        inIndex,
                                        0,
                                        0,
                                        0L,
                                        MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                    )
                                    inputDone = true
                                } else {
                                    codec.queueInputBuffer(
                                        inIndex,
                                        0,
                                        size,
                                        extractor.sampleTime,
                                        0,
                                    )
                                    extractor.advance()
                                }
                            }
                        }
                    }
                    val outIndex = codec.dequeueOutputBuffer(info, 10_000L)
                    if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val outputFormat = codec.outputFormat
                        sampleRate = outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        if (outputFormat.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            pcmEncoding = outputFormat.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        }
                    } else if (outIndex >= 0) {
                        val outputBuffer = codec.getOutputBuffer(outIndex)
                        if (outputBuffer != null && info.size > 0) {
                            val chunk = ByteArray(info.size)
                            outputBuffer.position(info.offset)
                            outputBuffer.limit(info.offset + info.size)
                            outputBuffer.get(chunk)
                            out.write(chunk)
                        }
                        codec.releaseOutputBuffer(outIndex, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }
            } finally {
                try {
                    codec.stop()
                } catch (_: Exception) {
                }
                codec.release()
            }
            var bytes = out.toByteArray()
            if (pcmEncoding == AudioFormat.ENCODING_PCM_FLOAT) {
                val floats = ByteBuffer.wrap(bytes)
                    .order(ByteOrder.LITTLE_ENDIAN)
                    .asFloatBuffer()
                val count = floats.remaining()
                val converted = ByteBuffer.allocate(count * 2)
                    .order(ByteOrder.LITTLE_ENDIAN)
                val shorts = converted.asShortBuffer()
                for (index in 0 until count) {
                    val value = floats.get().coerceIn(-1f, 1f)
                    shorts.put((value * 32767f).toInt().toShort())
                }
                bytes = converted.array()
            }
            return DecodedPcm(bytes, sampleRate, channels)
        } finally {
            extractor.release()
        }
    }
}
