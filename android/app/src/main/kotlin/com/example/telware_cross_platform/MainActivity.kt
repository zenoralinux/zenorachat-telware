package com.example.telware_cross_platform

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.graphics.Bitmap
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.os.Environment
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
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max
import kotlin.math.min

class MainActivity : FlutterActivity() {
    private val trimExecutor = Executors.newSingleThreadExecutor()
    private val galleryIndexExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
            "zenora/gallery_index"
        ).setMethodCallHandler { call, result ->
            if (call.method != "indexStickerMedia") {
                result.notImplemented()
            } else {
                indexStickerMedia(result)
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

    /**
     * Ask Android's MediaStore scanner to index WEBP/WEBM files in shared media
     * folders. PhotoManager reads from MediaStore, so this repairs missing or
     * stale MIME entries without copying user media into app-private storage.
     */
    private fun indexStickerMedia(result: MethodChannel.Result) {
        val preferences = getSharedPreferences("zenora_gallery_index", MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val lastScan = preferences.getLong("last_sticker_scan_ms", 0L)
        if (now - lastScan < 5 * 60 * 1000L) {
            result.success(0)
            return
        }

        galleryIndexExecutor.execute {
            try {
                val roots = listOf(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DCIM),
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES),
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                )
                val candidates = linkedMapOf<String, File>()
                for (root in roots) {
                    if (!root.isDirectory) continue
                    for (file in root.walkTopDown().maxDepth(5)) {
                        if (candidates.size >= 300) break
                        if (!file.isFile) continue
                        val extension = file.extension.lowercase()
                        if (extension == "webp" || extension == "webm") {
                            candidates[file.absolutePath] = file
                        }
                    }
                    if (candidates.size >= 300) break
                }

                if (candidates.isEmpty()) {
                    runOnUiThread { result.success(0) }
                    return@execute
                }

                preferences.edit().putLong("last_sticker_scan_ms", now).apply()
                val paths = candidates.values.map { it.absolutePath }.toTypedArray()
                val mimeTypes = candidates.values.map {
                    if (it.extension.equals("webp", ignoreCase = true)) "image/webp" else "video/webm"
                }.toTypedArray()
                val pending = AtomicInteger(paths.size)
                val indexed = AtomicInteger(0)

                MediaScannerConnection.scanFile(this, paths, mimeTypes) { _, uri ->
                    if (uri != null) indexed.incrementAndGet()
                    if (pending.decrementAndGet() == 0) {
                        runOnUiThread { result.success(indexed.get()) }
                    }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "GALLERY_MEDIA_INDEX_FAILED",
                        error.message ?: "Unable to index WEBP/WEBM gallery media.",
                        null
                    )
                }
            }
        }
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
        galleryIndexExecutor.shutdown()
        super.onDestroy()
    }
}
