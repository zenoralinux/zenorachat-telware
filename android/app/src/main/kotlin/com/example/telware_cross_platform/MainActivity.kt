package com.example.telware_cross_platform

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.content.ContentValues
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import android.graphics.Bitmap
import android.net.Uri
import android.media.MediaMetadataRetriever
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

class MainActivity : FlutterActivity() {
    private val trimExecutor = Executors.newSingleThreadExecutor()
    private var networkEventSink: EventChannel.EventSink? = null
    private var networkConnectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/data_storage/connectivity"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                networkEventSink = events
                registerNetworkCallback()
                publishNetworkState()
            }

            override fun onCancel(arguments: Any?) {
                unregisterNetworkCallback()
                networkEventSink = null
            }
        })

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zenora/data_storage"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "encryptSecret" -> {
                    try {
                        result.success(encryptStorageSecret(call.arguments as? String ?: ""))
                    } catch (error: Exception) {
                        result.error("SECRET_ENCRYPT_FAILED", error.message, null)
                    }
                }
                "decryptSecret" -> {
                    try {
                        result.success(decryptStorageSecret(call.arguments as? String ?: ""))
                    } catch (error: Exception) {
                        result.error("SECRET_DECRYPT_FAILED", error.message, null)
                    }
                }
                "getNetworkState" -> {
                    result.success(resolveNetworkState())
                }
                "getDeviceStorageInfo" -> {
                    try {
                        val stat = StatFs(Environment.getDataDirectory().absolutePath)
                        result.success(
                            mapOf(
                                "totalBytes" to stat.totalBytes,
                                "availableBytes" to stat.availableBytes
                            )
                        )
                    } catch (error: Exception) {
                        result.error("DEVICE_STORAGE_UNAVAILABLE", error.message, null)
                    }
                }
                "saveToGallery" -> {
                    val arguments = call.arguments as? Map<*, *>
                    val sourcePath = arguments?.get("path") as? String
                    val kind = (arguments?.get("kind") as? String ?: "photo").lowercase()
                    if (sourcePath.isNullOrBlank()) {
                        result.error("GALLERY_SOURCE_REQUIRED", "A local media file is required.", null)
                    } else {
                        trimExecutor.execute {
                            var inserted: Uri? = null
                            try {
                                val source = File(sourcePath)
                                if (!source.isFile || source.length() <= 0L) {
                                    throw IOException("The local media file is missing or empty.")
                                }
                                val isVideo = kind == "video"
                                val mime = android.webkit.MimeTypeMap.getSingleton()
                                    .getMimeTypeFromExtension(source.extension.lowercase())
                                    ?: if (isVideo) "video/mp4" else "image/jpeg"
                                val collection = if (isVideo) {
                                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                                } else {
                                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                                }
                                val relativeDirectory = if (isVideo) {
                                    Environment.DIRECTORY_MOVIES + "/Zenora Chat"
                                } else {
                                    Environment.DIRECTORY_PICTURES + "/Zenora Chat"
                                }
                                val values = ContentValues().apply {
                                    put(MediaStore.MediaColumns.DISPLAY_NAME, source.name)
                                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                        put(MediaStore.MediaColumns.RELATIVE_PATH, relativeDirectory)
                                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                                    }
                                }
                                val resolver = applicationContext.contentResolver
                                inserted = resolver.insert(collection, values)
                                    ?: throw IOException("Android could not create a gallery entry.")
                                resolver.openOutputStream(inserted!!, "w")?.use { output ->
                                    source.inputStream().use { input -> input.copyTo(output) }
                                } ?: throw IOException("Android could not open the gallery destination.")
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    val ready = ContentValues().apply {
                                        put(MediaStore.MediaColumns.IS_PENDING, 0)
                                    }
                                    resolver.update(inserted!!, ready, null, null)
                                }
                                runOnUiThread { result.success(true) }
                            } catch (error: Exception) {
                                try {
                                    inserted?.let { applicationContext.contentResolver.delete(it, null, null) }
                                } catch (_: Exception) {}
                                runOnUiThread {
                                    result.error(
                                        "GALLERY_SAVE_FAILED",
                                        error.message ?: "Could not save this media to the gallery.",
                                        null
                                    )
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

    private fun storageSecretKey(): SecretKey {
        val alias = "ZenoraDataStorageProxyKey"
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        val existing = keyStore.getKey(alias, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore"
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }

    private fun encryptStorageSecret(value: String): String {
        if (value.isEmpty()) return ""
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, storageSecretKey())
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(cipher.iv + encrypted, Base64.NO_WRAP)
    }

    private fun decryptStorageSecret(value: String): String {
        if (value.isEmpty()) return ""
        val combined = Base64.decode(value, Base64.NO_WRAP)
        if (combined.size <= 12) throw IOException("Encrypted proxy credential is invalid.")
        val iv = combined.copyOfRange(0, 12)
        val ciphertext = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, storageSecretKey(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(ciphertext), Charsets.UTF_8)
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

    private fun resolveNetworkState(): Map<String, Any> {
        return try {
            val connectivity = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
            val active = connectivity.activeNetwork
            val activeCapabilities = active?.let {
                connectivity.getNetworkCapabilities(it)
            }
            val vpnActive = activeCapabilities?.hasTransport(
                NetworkCapabilities.TRANSPORT_VPN
            ) == true
            val activeIsPhysical = activeCapabilities != null && (
                activeCapabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    activeCapabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
                )

            val physicalCandidates = connectivity.allNetworks.asSequence()
                .filter { it != active }
                .mapNotNull { network ->
                    connectivity.getNetworkCapabilities(network)
                }
                .filter { capabilities ->
                    !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                        capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                        (capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR))
                }
                .toList()

            val validatedCandidates = physicalCandidates.filter {
                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            }
            val candidateTransports = validatedCandidates.map {
                when {
                    it.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                    it.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
                    else -> "unknown"
                }
            }.distinct()
            // Android's public API does not expose a guaranteed VPN-to-network
            // underlay mapping. When multiple physical transports are plausible,
            // fail closed instead of silently choosing Wi-Fi.
            val ambiguousVpnUnderlay = vpnActive && candidateTransports.size > 1
            // When the VPN hides its exact underlay, do not accidentally
            // apply the mobile-data policy to a potentially roaming cellular
            // route. Roaming is the conservative classification.
            val possiblyRoamingVpnUnderlay = vpnActive &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                validatedCandidates.any { capabilities ->
                    capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) &&
                        !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)
                }

            val physicalCapabilities = when {
                activeIsPhysical -> activeCapabilities
                ambiguousVpnUnderlay -> null
                else -> (if (validatedCandidates.isNotEmpty()) validatedCandidates
                         else physicalCandidates)
                    .sortedWith(
                        compareByDescending<NetworkCapabilities> {
                            it.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                        }.thenByDescending {
                            it.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                        }
                    )
                    .firstOrNull()
            }

            if (physicalCapabilities == null) {
                mapOf(
                    "transport" to "unknown",
                    "underlyingTransport" to "unknown",
                    "roaming" to possiblyRoamingVpnUnderlay,
                    "connected" to (vpnActive && activeCapabilities?.hasCapability(
                        NetworkCapabilities.NET_CAPABILITY_INTERNET
                    ) == true),
                    // Physical underlay ambiguity does not make the VPN's
                    // validated Internet unusable. Dart classifies the profile
                    // conservatively from isActiveNetworkMetered in this case.
                    "validated" to (vpnActive && activeCapabilities?.hasCapability(
                        NetworkCapabilities.NET_CAPABILITY_VALIDATED
                    ) == true),
                    "metered" to connectivity.isActiveNetworkMetered,
                    "vpnActive" to vpnActive
                )
            } else {
                val isWifi = physicalCapabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                val isCellular = physicalCapabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
                val roaming = isCellular &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                    !physicalCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)
                val transport = when {
                    isWifi -> "wifi"
                    isCellular && roaming -> "roaming"
                    isCellular -> "mobile"
                    else -> "unknown"
                }
                mapOf(
                    "transport" to transport,
                    "underlyingTransport" to transport,
                    "roaming" to roaming,
                    "connected" to physicalCapabilities.hasCapability(
                        NetworkCapabilities.NET_CAPABILITY_INTERNET
                    ),
                    "validated" to physicalCapabilities.hasCapability(
                        NetworkCapabilities.NET_CAPABILITY_VALIDATED
                    ),
                    "metered" to connectivity.isActiveNetworkMetered,
                    "vpnActive" to vpnActive
                )
            }
        } catch (_: Exception) {
            mapOf(
                "transport" to "unknown",
                "underlyingTransport" to "unknown",
                "roaming" to false,
                "connected" to false,
                "validated" to false,
                "metered" to true,
                "vpnActive" to false
            )
        }
    }

    private fun registerNetworkCallback() {
        if (networkCallback != null) return
        try {
            val connectivity = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
            networkConnectivityManager = connectivity
            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    publishNetworkState()
                }

                override fun onLost(network: Network) {
                    publishNetworkState()
                }

                override fun onCapabilitiesChanged(
                    network: Network,
                    networkCapabilities: NetworkCapabilities
                ) {
                    publishNetworkState()
                }
            }
            networkCallback = callback
            val request = NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build()
            connectivity.registerNetworkCallback(request, callback)
        } catch (_: Exception) {
            networkCallback = null
        }
    }

    private fun unregisterNetworkCallback() {
        val callback = networkCallback ?: return
        try {
            networkConnectivityManager?.unregisterNetworkCallback(callback)
        } catch (_: Exception) {
        } finally {
            networkCallback = null
            networkConnectivityManager = null
        }
    }

    private fun publishNetworkState() {
        runOnUiThread {
            networkEventSink?.success(resolveNetworkState())
        }
    }

    override fun onDestroy() {
        unregisterNetworkCallback()
        trimExecutor.shutdown()
        super.onDestroy()
    }
}
