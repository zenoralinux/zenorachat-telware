package com.example.telware_cross_platform

import android.content.Context
import android.content.ContentValues
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.telephony.TelephonyManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.graphics.Bitmap
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.EventChannel
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

class MainActivity : AudioServiceActivity() {
    private val trimExecutor = Executors.newSingleThreadExecutor()
    private val mediaStoreExecutor = Executors.newSingleThreadExecutor()
    private var autoDownloadNetworkCallback: ConnectivityManager.NetworkCallback? = null
    private var autoDownloadNetworkSink: EventChannel.EventSink? = null

    private fun currentAutoDownloadNetworkType(): String {
        val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            val legacyInfo = connectivity.activeNetworkInfo ?: return "offline"
            if (legacyInfo.type == ConnectivityManager.TYPE_MOBILE) {
                val roaming = try {
                    (getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager).isNetworkRoaming
                } catch (_: Exception) {
                    false
                }
                return if (roaming) "roaming" else "mobile"
            }
            return if (connectivity.isActiveNetworkMetered) "mobile" else "wifi"
        }

        val network = connectivity.activeNetwork ?: return "offline"
        val capabilities = connectivity.getNetworkCapabilities(network) ?: return "offline"

        if (capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                return if (capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)) {
                    "mobile"
                } else {
                    "roaming"
                }
            }
            val roaming = try {
                (getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager).isNetworkRoaming
            } catch (_: SecurityException) {
                false
            } catch (_: Exception) {
                false
            }
            return if (roaming) "roaming" else "mobile"
        }

        if (capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) {
            return if (connectivity.isActiveNetworkMetered) "mobile" else "wifi"
        }

        // VPN and other transports inherit Android's metered-network decision.
        return if (connectivity.isActiveNetworkMetered) "mobile" else "wifi"
    }

    private fun emitAutoDownloadNetworkType() {
        val value = currentAutoDownloadNetworkType()
        runOnUiThread { autoDownloadNetworkSink?.success(value) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/autodownload_network"
        ).setMethodCallHandler { call, result ->
            if (call.method == "getNetworkType") {
                result.success(currentAutoDownloadNetworkType())
            } else {
                result.notImplemented()
            }
        }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/autodownload_network_events"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                autoDownloadNetworkSink = events
                val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                val callback = object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) {
                        emitAutoDownloadNetworkType()
                    }

                    override fun onLost(network: Network) {
                        emitAutoDownloadNetworkType()
                    }

                    override fun onCapabilitiesChanged(
                        network: Network,
                        networkCapabilities: NetworkCapabilities
                    ) {
                        emitAutoDownloadNetworkType()
                    }
                }
                autoDownloadNetworkCallback = callback
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        connectivity.registerDefaultNetworkCallback(callback)
                    } else {
                        val request = NetworkRequest.Builder()
                            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                            .build()
                        connectivity.registerNetworkCallback(request, callback)
                    }
                    events?.success(currentAutoDownloadNetworkType())
                } catch (error: Exception) {
                    events?.error("NETWORK_CALLBACK_UNAVAILABLE", error.message, null)
                }
            }

            override fun onCancel(arguments: Any?) {
                val callback = autoDownloadNetworkCallback
                if (callback != null) {
                    try {
                        val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                        connectivity.unregisterNetworkCallback(callback)
                    } catch (_: Exception) {
                    }
                }
                autoDownloadNetworkCallback = null
                autoDownloadNetworkSink = null
            }
        })

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/downloads"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAndroidSdkInt" -> result.success(Build.VERSION.SDK_INT)
                "saveFile" -> {
                    val arguments = call.arguments as? Map<*, *>
                    val sourcePath = arguments?.get("path") as? String
                    val fileName = arguments?.get("fileName") as? String
                    val mime = arguments?.get("mime") as? String

                    if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                        result.error(
                            "DOWNLOAD_EXPORT_ARGUMENTS_INVALID",
                            "A downloaded file and filename are required.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    mediaStoreExecutor.execute {
                        try {
                            val savedLocation = saveFileToDownloads(
                                sourcePath = sourcePath,
                                fileName = fileName,
                                mimeType = mime.orEmpty()
                            )
                            runOnUiThread { result.success(savedLocation) }
                        } catch (error: Exception) {
                            runOnUiThread {
                                result.error(
                                    "DOWNLOAD_EXPORT_FAILED",
                                    error.message ?: "Unable to save this file to Downloads.",
                                    null
                                )
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/media_store"
        ).setMethodCallHandler { call, result ->
            if (call.method != "saveAudio") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val arguments = call.arguments as? Map<*, *>
            val sourcePath = arguments?.get("path") as? String
            val fileName = arguments?.get("fileName") as? String
            val mime = arguments?.get("mime") as? String
            val title = arguments?.get("title") as? String
            val artist = arguments?.get("artist") as? String
            val album = arguments?.get("album") as? String

            if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                result.error("MUSIC_EXPORT_ARGUMENTS_INVALID", "A local music file and filename are required.", null)
                return@setMethodCallHandler
            }

            mediaStoreExecutor.execute {
                try {
                    val savedUri = saveAudioToMusicCollection(
                        sourcePath = sourcePath,
                        fileName = fileName,
                        mimeType = mime.orEmpty(),
                        title = title.orEmpty(),
                        artist = artist.orEmpty(),
                        album = album.orEmpty()
                    )
                    runOnUiThread { result.success(savedUri.toString()) }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error(
                            "MUSIC_EXPORT_FAILED",
                            error.message ?: "Unable to save this music file.",
                            null
                        )
                    }
                }
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/local_media"
        ).setMethodCallHandler { call, result ->
            if (call.method != "extractAudioMetadata") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val arguments = call.arguments as? Map<*, *>
            val filePath = arguments?.get("path") as? String
            if (filePath.isNullOrBlank()) {
                result.error("LOCAL_AUDIO_PATH_REQUIRED", "A local audio file path is required.", null)
                return@setMethodCallHandler
            }

            trimExecutor.execute {
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(filePath)
                    val metadata = mapOf(
                        "title" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE),
                        "artist" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST),
                        "album" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM),
                        "durationMilliseconds" to (retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L),
                        "artwork" to retriever.embeddedPicture
                    )
                    runOnUiThread { result.success(metadata) }
                } catch (_: Exception) {
                    // Unsupported or missing tags should not hide a playable audio file.
                    runOnUiThread {
                        result.success(
                            mapOf(
                                "title" to null,
                                "artist" to null,
                                "album" to null,
                                "durationMilliseconds" to 0L,
                                "artwork" to null
                            )
                        )
                    }
                } finally {
                    try { retriever.release() } catch (_: Exception) {}
                }
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora_video/trim"
        ).setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            when (call.method) {
                "prepareGifVideo" -> {
                    val input = arguments?.get("inputPath") as? String
                    val output = arguments?.get("outputPath") as? String
                    if (input.isNullOrBlank() || output.isNullOrBlank()) {
                        result.error(
                            "GIF_VIDEO_ARGUMENTS_INVALID",
                            "An input video and output MP4 path are required.",
                            null
                        )
                    } else {
                        prepareVideoAsGif(input, output, result)
                    }
                }
                "trimVideo" -> {
                    val input = arguments?.get("inputPath") as? String
                    val output = arguments?.get("outputPath") as? String
                    val start = (arguments?.get("startMilliseconds") as? Number)?.toLong()
                    val end = (arguments?.get("endMilliseconds") as? Number)?.toLong()
                    if (input.isNullOrBlank() || output.isNullOrBlank() || start == null || end == null) {
                        result.error("VIDEO_NOTE_TRIM_ARGUMENTS_INVALID", "Input, output and trim range are required.", null)
                    } else {
                        trimVideoNote(input, output, start, end, result)
                    }
                }
                "mergeVideos" -> {
                    val inputPaths = (arguments?.get("inputPaths") as? List<*>)
                        ?.mapNotNull { it as? String }
                        ?: emptyList()
                    val output = arguments?.get("outputPath") as? String
                    if (inputPaths.size < 2 || output.isNullOrBlank()) {
                        result.error(
                            "VIDEO_NOTE_MERGE_ARGUMENTS_INVALID",
                            "At least two input segments and an output path are required.",
                            null
                        )
                    } else {
                        mergeVideoNoteSegments(inputPaths, output, result)
                    }
                }
                "extractFrames" -> {
                    val input = arguments?.get("inputPath") as? String
                    val directory = arguments?.get("outputDirectory") as? String
                    val duration = (arguments?.get("durationMilliseconds") as? Number)?.toLong()
                    val count = (arguments?.get("count") as? Number)?.toInt() ?: 12
                    if (input.isNullOrBlank() || directory.isNullOrBlank() || duration == null) {
                        result.error("VIDEO_NOTE_FRAMES_ARGUMENTS_INVALID", "A video file and output directory are required.", null)
                    } else {
                        trimExecutor.execute {
                            try {
                                val frames = extractVideoFrames(input, directory, duration, count)
                                runOnUiThread { result.success(frames) }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error("VIDEO_NOTE_FRAMES_FAILED", error.message ?: "Frame extraction failed.", null)
                                }
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora_voice/trim"
        ).setMethodCallHandler { call, result ->
            if (call.method != "trimAudio") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val arguments = call.arguments as? Map<*, *>
            val inputPath = arguments?.get("inputPath") as? String
            val outputPath = arguments?.get("outputPath") as? String
            val startMs = (arguments?.get("startMilliseconds") as? Number)?.toLong()
            val endMs = (arguments?.get("endMilliseconds") as? Number)?.toLong()

            if (inputPath.isNullOrBlank() || outputPath.isNullOrBlank() ||
                startMs == null || endMs == null || startMs < 0 || endMs - startMs < 120
            ) {
                result.error("VOICE_TRIM_ARGUMENTS_INVALID", "Invalid voice trim range.", null)
                return@setMethodCallHandler
            }

            trimExecutor.execute {
                try {
                    val duration = trimAacFile(inputPath, outputPath, startMs, endMs)
                    runOnUiThread {
                        result.success(
                            mapOf(
                                "path" to outputPath,
                                "durationMilliseconds" to duration
                            )
                        )
                    }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error(
                            "VOICE_TRIM_FAILED",
                            error.message ?: "Unable to trim the voice recording.",
                            null
                        )
                    }
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora_voice/waveform"
        ).setMethodCallHandler { call, result ->
            if (call.method != "extractWaveform") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val arguments = call.arguments as? Map<*, *>
            val filePath = arguments?.get("filePath") as? String
            val sampleCount =
                (arguments?.get("sampleCount") as? Number)?.toInt() ?: 52

            if (filePath.isNullOrBlank() || sampleCount < 1) {
                result.error(
                    "VOICE_WAVEFORM_ARGUMENTS_INVALID",
                    "A local audio file and sample count are required.",
                    null
                )
                return@setMethodCallHandler
            }

            trimExecutor.execute {
                try {
                    val waveform = VoiceWaveformExtractor.extract(filePath, sampleCount)
                    runOnUiThread { result.success(waveform) }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error(
                            "VOICE_WAVEFORM_EXTRACTION_FAILED",
                            error.message ?: "Unable to decode the voice waveform.",
                            null
                        )
                    }
                }
            }
        }
    }

    private fun saveFileToDownloads(
        sourcePath: String,
        fileName: String,
        mimeType: String
    ): String {
        val source = File(sourcePath)
        if (!source.isFile || source.length() <= 0L) {
            throw IOException("The downloaded file is missing or empty.")
        }

        val cleanName = fileName
            .substringAfterLast('/')
            .substringAfterLast(92.toChar())
            .filterNot { Character.isISOControl(it) }
            .replace(Regex("[<>:\"|?*]"), "_")
            .trim()
            .ifBlank { "Zenora-file-${System.currentTimeMillis()}" }
        val cleanMime = mimeType.trim().ifBlank { "application/octet-stream" }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collection = MediaStore.Downloads.getContentUri(
                MediaStore.VOLUME_EXTERNAL_PRIMARY
            )
            val relativePath = Environment.DIRECTORY_DOWNLOADS + "/ZenoraChat"
            val dot = cleanName.lastIndexOf('.')
            val baseName = if (dot > 0) cleanName.substring(0, dot) else cleanName
            val extension = if (dot > 0) cleanName.substring(dot) else ""

            fun alreadyExists(candidate: String): Boolean {
                val cursor = contentResolver.query(
                    collection,
                    arrayOf(MediaStore.MediaColumns._ID),
                    MediaStore.MediaColumns.RELATIVE_PATH + "=? AND " +
                        MediaStore.MediaColumns.DISPLAY_NAME + "=?",
                    arrayOf(relativePath, candidate),
                    null
                )
                return cursor?.use { it.moveToFirst() } ?: false
            }

            var displayName = cleanName
            var suffix = 1
            while (alreadyExists(displayName)) {
                displayName = "$baseName ($suffix)$extension"
                suffix++
            }

            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, cleanMime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(collection, values)
                ?: throw IOException("Android could not create a Downloads item.")
            try {
                val output = contentResolver.openOutputStream(uri, "w")
                    ?: throw IOException("Android could not open the Downloads item.")
                source.inputStream().use { input ->
                    output.use { input.copyTo(it) }
                }
                val ready = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                contentResolver.update(uri, ready, null, null)
                return uri.toString()
            } catch (error: Exception) {
                try { contentResolver.delete(uri, null, null) } catch (_: Exception) {}
                throw error
            }
        }

        // Android 9 and earlier require the legacy WRITE_EXTERNAL_STORAGE grant.
        val downloadsDirectory = Environment
            .getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            .resolve("ZenoraChat")
        if (!downloadsDirectory.exists() && !downloadsDirectory.mkdirs()) {
            throw IOException("Unable to create the ZenoraChat Downloads folder.")
        }

        val dot = cleanName.lastIndexOf('.')
        val baseName = if (dot > 0) cleanName.substring(0, dot) else cleanName
        val extension = if (dot > 0) cleanName.substring(dot) else ""
        var destination = File(downloadsDirectory, cleanName)
        var suffix = 1
        while (destination.exists()) {
            destination = File(downloadsDirectory, "$baseName ($suffix)$extension")
            suffix++
        }

        source.inputStream().use { input ->
            destination.outputStream().use { output -> input.copyTo(output) }
        }
        MediaScannerConnection.scanFile(
            this,
            arrayOf(destination.absolutePath),
            arrayOf(cleanMime),
            null
        )
        return destination.absolutePath
    }

    private fun saveAudioToMusicCollection(
        sourcePath: String,
        fileName: String,
        mimeType: String,
        title: String,
        artist: String,
        album: String
    ): Uri {
        val source = File(sourcePath)
        if (!source.isFile || source.length() <= 0L) {
            throw IOException("The downloaded music file is missing or empty.")
        }

        val cleanName = fileName
            .substringAfterLast('/')
            .substringAfterLast(92.toChar())
            .filterNot { Character.isISOControl(it) }
            .trim()
            .ifBlank { "Music-${System.currentTimeMillis()}.audio" }
        val cleanMime = mimeType.trim().ifBlank { "audio/mpeg" }
        if (!cleanMime.startsWith("audio/")) {
            throw IOException("The selected file is not an audio file.")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collection = MediaStore.Audio.Media.getContentUri(
                MediaStore.VOLUME_EXTERNAL_PRIMARY
            )
            val relativePath = Environment.DIRECTORY_MUSIC + "/ZenoraChat"
            var displayName = cleanName
            val existing = contentResolver.query(
                collection,
                arrayOf(MediaStore.Audio.Media._ID, MediaStore.Audio.Media.SIZE),
                MediaStore.MediaColumns.RELATIVE_PATH + "=? AND " +
                    MediaStore.MediaColumns.DISPLAY_NAME + "=?",
                arrayOf(relativePath, cleanName),
                null
            )
            existing?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val existingSize = cursor.getLong(1)
                    if (existingSize == source.length()) {
                        val id = cursor.getLong(0)
                        return Uri.withAppendedPath(collection, id.toString())
                    }
                    val base = File(cleanName).nameWithoutExtension
                    val extension = File(cleanName).extension
                    displayName = base + "-" + System.currentTimeMillis() +
                        if (extension.isBlank()) "" else ".$extension"
                }
            }

            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, cleanMime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.Audio.Media.TITLE, title.ifBlank { displayName })
                put(MediaStore.Audio.Media.ARTIST, artist)
                put(MediaStore.Audio.Media.ALBUM, album)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(collection, values)
                ?: throw IOException("Android could not create a Music library item.")
            try {
                val output = contentResolver.openOutputStream(uri, "w")
                    ?: throw IOException("Android could not open the Music library item.")
                source.inputStream().use { input ->
                    output.use { input.copyTo(it) }
                }
                val ready = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                contentResolver.update(uri, ready, null, null)
                return uri
            } catch (error: Exception) {
                try { contentResolver.delete(uri, null, null) } catch (_: Exception) {}
                throw error
            }
        }

        // Legacy fallback for Android 9 and earlier, where RELATIVE_PATH and
        // pending MediaStore inserts are not available.
        val musicDirectory = Environment
            .getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
            .resolve("ZenoraChat")
        if (!musicDirectory.exists() && !musicDirectory.mkdirs()) {
            throw IOException("Unable to create the ZenoraChat Music folder.")
        }
        var destination = File(musicDirectory, cleanName)
        if (destination.exists()) {
            if (destination.length() == source.length()) {
                val existingUri = contentResolver.query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.Audio.Media._ID),
                    MediaStore.MediaColumns.DATA + "=?",
                    arrayOf(destination.absolutePath),
                    null
                )
                existingUri?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        return Uri.withAppendedPath(
                            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                            cursor.getLong(0).toString()
                        )
                    }
                }
            }
            val base = destination.nameWithoutExtension
            val extension = destination.extension
            destination = File(
                musicDirectory,
                base + "-" + System.currentTimeMillis() +
                    if (extension.isBlank()) "" else ".$extension"
            )
        }
        source.inputStream().use { input ->
            destination.outputStream().use { output -> input.copyTo(output) }
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DATA, destination.absolutePath)
            put(MediaStore.MediaColumns.DISPLAY_NAME, destination.name)
            put(MediaStore.MediaColumns.MIME_TYPE, cleanMime)
            put(MediaStore.Audio.Media.TITLE, title.ifBlank { destination.name })
            put(MediaStore.Audio.Media.ARTIST, artist)
            put(MediaStore.Audio.Media.ALBUM, album)
        }
        return contentResolver.insert(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            values
        ) ?: throw IOException("Android could not index the saved music file.")
    }

    private fun trimAacFile(
        inputPath: String,
        outputPath: String,
        startMilliseconds: Long,
        endMilliseconds: Long
    ): Long {
        val input = File(inputPath)
        if (!input.isFile || input.length() <= 0L) {
            throw IOException("The original voice recording is missing.")
        }

        val output = File(outputPath)
        output.parentFile?.mkdirs()
        if (output.exists() && !output.delete()) {
            throw IOException("Unable to replace the temporary trim output.")
        }

        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var completed = false

        try {
            extractor.setDataSource(input.absolutePath)
            var sourceTrack = -1
            var sourceFormat: MediaFormat? = null

            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    sourceTrack = index
                    sourceFormat = format
                    break
                }
            }

            if (sourceTrack < 0 || sourceFormat == null) {
                throw IOException("No supported audio track was found.")
            }

            muxer = MediaMuxer(output.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val outputTrack = muxer.addTrack(sourceFormat)
            muxer.start()
            muxerStarted = true
            extractor.selectTrack(sourceTrack)

            val startUs = startMilliseconds * 1000L
            val endUs = endMilliseconds * 1000L
            extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            val maxInputSize = try {
                sourceFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
            } catch (_: Exception) {
                512 * 1024
            }
            val bufferCapacity = max(256 * 1024, min(maxInputSize, 8 * 1024 * 1024))
            val buffer = ByteBuffer.allocateDirect(bufferCapacity)
            val info = MediaCodec.BufferInfo()
            var samplesWritten = 0
            var previousPresentationTimeUs = -1L

            while (true) {
                val sampleTimeUs = extractor.sampleTime
                if (sampleTimeUs < 0L || sampleTimeUs >= endUs) break

                if (sampleTimeUs >= startUs) {
                    buffer.clear()
                    val sampleSize = extractor.readSampleData(buffer, 0)
                    if (sampleSize <= 0) break

                    val presentationTimeUs = max(0L, sampleTimeUs - startUs)
                    if (presentationTimeUs >= previousPresentationTimeUs) {
                        info.offset = 0
                        info.size = sampleSize
                        info.presentationTimeUs = presentationTimeUs
                        info.flags = extractor.sampleFlags
                        buffer.position(0)
                        muxer.writeSampleData(outputTrack, buffer, info)
                        previousPresentationTimeUs = presentationTimeUs
                        samplesWritten += 1
                    }
                }

                if (!extractor.advance()) break
            }

            if (samplesWritten == 0) {
                throw IOException("The selected range does not contain playable audio frames.")
            }

            muxer.stop()
            muxerStarted = false
            completed = true
            return endMilliseconds - startMilliseconds
        } finally {
            if (muxerStarted) {
                try {
                    muxer?.stop()
                } catch (_: Exception) {
                }
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
            if (!completed && output.exists()) {
                try {
                    output.delete()
                } catch (_: Exception) {
                }
            }
        }
    }


    @OptIn(UnstableApi::class)
    private fun mergeVideoNoteSegments(
        inputPaths: List<String>,
        outputPath: String,
        result: MethodChannel.Result
    ) {
        val inputs = inputPaths.map { File(it) }
        if (inputs.any { !it.isFile || it.length() <= 0L }) {
            result.error(
                "VIDEO_NOTE_MERGE_INPUT_MISSING",
                "One or more recorded camera segments are missing.",
                null
            )
            return
        }

        val output = File(outputPath)
        output.parentFile?.mkdirs()
        if (output.exists()) output.delete()

        try {
            val editedItems = inputs.map { input ->
                EditedMediaItem.Builder(
                    MediaItem.fromUri(Uri.fromFile(input))
                ).build()
            }
            // Media3 normalizes differing camera dimensions/codecs into one
            // MP4 while preserving the microphone audio from each segment.
            val sequence = EditedMediaItemSequence.Builder()
                .addItems(editedItems)
                .build()
            val composition = Composition.Builder(sequence).build()
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(
                        composition: Composition,
                        exportResult: ExportResult
                    ) {
                        if (output.isFile && output.length() > 0L) {
                            result.success(output.absolutePath)
                        } else {
                            result.error(
                                "VIDEO_NOTE_MERGE_EMPTY",
                                "The merged Video Note export is empty.",
                                null
                            )
                        }
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException
                    ) {
                        if (output.exists()) output.delete()
                        result.error(
                            "VIDEO_NOTE_MERGE_FAILED",
                            exportException.message ?: "Media3 could not merge camera segments.",
                            null
                        )
                    }
                })
                .build()
            transformer.start(composition, output.absolutePath)
        } catch (error: Exception) {
            if (output.exists()) output.delete()
            result.error(
                "VIDEO_NOTE_MERGE_FAILED",
                error.message ?: "Unable to merge Video Note camera segments.",
                null
            )
        }
    }

    @OptIn(UnstableApi::class)
    private fun prepareVideoAsGif(
        inputPath: String,
        outputPath: String,
        result: MethodChannel.Result
    ) {
        val input = File(inputPath)
        if (!input.isFile || input.length() <= 0L) {
            result.error(
                "GIF_VIDEO_INPUT_MISSING",
                "The selected source video is missing or empty.",
                null
            )
            return
        }

        val output = File(outputPath)
        output.parentFile?.mkdirs()
        if (output.exists() && !output.delete()) {
            result.error(
                "GIF_VIDEO_OUTPUT_UNAVAILABLE",
                "The temporary MP4 output could not be replaced.",
                null
            )
            return
        }

        try {
            // Telegram-style animations are H.264 MP4 videos without an audio track.
            val edited = EditedMediaItem.Builder(
                MediaItem.fromUri(Uri.fromFile(input))
            )
                .setRemoveAudio(true)
                .build()
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(
                        composition: Composition,
                        exportResult: ExportResult
                    ) {
                        if (output.isFile && output.length() > 0L) {
                            result.success(output.absolutePath)
                        } else {
                            result.error(
                                "GIF_VIDEO_EXPORT_EMPTY",
                                "The silent MP4 conversion produced an empty file.",
                                null
                            )
                        }
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException
                    ) {
                        if (output.exists()) output.delete()
                        result.error(
                            "GIF_VIDEO_EXPORT_FAILED",
                            exportException.message ?: "Media3 could not prepare the animation.",
                            null
                        )
                    }
                })
                .build()
            transformer.start(edited, output.absolutePath)
        } catch (error: Exception) {
            if (output.exists()) output.delete()
            result.error(
                "GIF_VIDEO_EXPORT_FAILED",
                error.message ?: "Unable to prepare the animation.",
                null
            )
        }
    }

    @OptIn(UnstableApi::class)
    private fun trimVideoNote(
        inputPath: String,
        outputPath: String,
        startMs: Long,
        endMs: Long,
        result: MethodChannel.Result
    ) {
        val input = File(inputPath)
        if (!input.isFile || input.length() <= 0L || startMs < 0L || endMs - startMs < 1000L) {
            result.error("VIDEO_NOTE_TRIM_ARGUMENTS_INVALID", "Invalid input file or trim range.", null)
            return
        }
        val output = File(outputPath)
        output.parentFile?.mkdirs()
        if (output.exists()) output.delete()
        try {
            val clipping = MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(startMs)
                .setEndPositionMs(endMs)
                .build()
            val item = MediaItem.Builder()
                .setUri(Uri.fromFile(input))
                .setClippingConfiguration(clipping)
                .build()
            val edited = EditedMediaItem.Builder(item).build()
            val transformer = Transformer.Builder(this)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        val bytes = if (output.exists()) output.length() else 0L
                        if (bytes <= 0L) {
                            result.error("VIDEO_NOTE_TRIM_EMPTY", "The trimmed video export is empty.", null)
                        } else {
                            result.success(mapOf(
                                "path" to output.absolutePath,
                                "durationMilliseconds" to (endMs - startMs)
                            ))
                        }
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException
                    ) {
                        if (output.exists()) output.delete()
                        result.error("VIDEO_NOTE_TRIM_FAILED", exportException.message ?: "Media3 export failed.", null)
                    }
                })
                .build()
            transformer.start(edited, output.absolutePath)
        } catch (error: Exception) {
            if (output.exists()) output.delete()
            result.error("VIDEO_NOTE_TRIM_FAILED", error.message ?: "Unable to trim the video note.", null)
        }
    }

    private fun extractVideoFrames(
        inputPath: String,
        outputDirectory: String,
        durationMs: Long,
        requestedCount: Int
    ): List<String> {
        val input = File(inputPath)
        if (!input.isFile || input.length() <= 0L || durationMs <= 0L) {
            throw IOException("The video note source is missing or empty.")
        }
        val directory = File(outputDirectory)
        if (!directory.exists() && !directory.mkdirs()) {
            throw IOException("Unable to create the video-note frame cache.")
        }
        val count = requestedCount.coerceIn(4, 18)
        val retriever = MediaMetadataRetriever()
        val saved = mutableListOf<String>()
        try {
            retriever.setDataSource(input.absolutePath)
            for (index in 0 until count) {
                val timeMs = if (count == 1) 0L else (durationMs - 1L) * index / (count - 1)
                val bitmap = retriever.getFrameAtTime(
                    timeMs * 1000L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                ) ?: continue
                try {
                    val scale = min(1.0, 144.0 / max(bitmap.width, bitmap.height))
                    val width = max(1, (bitmap.width * scale).toInt())
                    val height = max(1, (bitmap.height * scale).toInt())
                    val scaled = if (width != bitmap.width || height != bitmap.height)
                        Bitmap.createScaledBitmap(bitmap, width, height, true) else bitmap
                    val target = File(directory, "frame_" + System.nanoTime() + "_" + index + ".jpg")
                    target.outputStream().use { stream ->
                        scaled.compress(Bitmap.CompressFormat.JPEG, 72, stream)
                    }
                    saved.add(target.absolutePath)
                    if (scaled !== bitmap) scaled.recycle()
                } finally {
                    bitmap.recycle()
                }
            }
        } finally {
            retriever.release()
        }
        if (saved.isEmpty()) throw IOException("No video frames could be extracted.")
        return saved
    }

    override fun onDestroy() {
        trimExecutor.shutdown()
        super.onDestroy()
    }
}
