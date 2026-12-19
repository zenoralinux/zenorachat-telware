package com.example.telware_cross_platform

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaMetadataRetriever
import android.graphics.Bitmap
import android.os.Build
import java.io.ByteArrayOutputStream
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Composition
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

class MainActivity : FlutterActivity() {
    private val trimExecutor = Executors.newSingleThreadExecutor()
    private val activeVideoNoteTransformers = mutableMapOf<String, Transformer>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
            "zenora_video_note/media"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "extractPreview" -> {
                    val arguments = call.arguments as? Map<*, *>
                    val filePath = arguments?.get("filePath") as? String
                    val frameCount = (arguments?.get("frameCount") as? Number)
                        ?.toInt()?.coerceIn(2, 20) ?: 12
                    if (filePath.isNullOrBlank()) {
                        result.error("VIDEO_NOTE_PREVIEW_ARGUMENTS_INVALID", "A local Video Note file is required.", null)
                        return@setMethodCallHandler
                    }
                    trimExecutor.execute {
                        try {
                            val preview = extractVideoNotePreview(filePath, frameCount)
                            runOnUiThread { result.success(preview) }
                        } catch (error: Exception) {
                            runOnUiThread {
                                result.error(
                                    "VIDEO_NOTE_PREVIEW_FAILED",
                                    error.message ?: "Unable to inspect the Video Note.",
                                    null
                                )
                            }
                        }
                    }
                }
                "trimVideo" -> {
                    val arguments = call.arguments as? Map<*, *>
                    val inputPath = arguments?.get("inputPath") as? String
                    val outputPath = arguments?.get("outputPath") as? String
                    val startMs = (arguments?.get("startMilliseconds") as? Number)?.toLong()
                    val endMs = (arguments?.get("endMilliseconds") as? Number)?.toLong()
                    if (inputPath.isNullOrBlank() || outputPath.isNullOrBlank() ||
                        startMs == null || endMs == null || startMs < 0 ||
                        endMs - startMs < 350
                    ) {
                        result.error("VIDEO_NOTE_TRIM_ARGUMENTS_INVALID", "Invalid Video Note trim range.", null)
                        return@setMethodCallHandler
                    }
                    val input = File(inputPath)
                    if (!input.isFile || input.length() <= 0L) {
                        result.error("VIDEO_NOTE_SOURCE_MISSING", "The original Video Note is missing.", null)
                        return@setMethodCallHandler
                    }
                    val output = File(outputPath)
                    output.parentFile?.mkdirs()
                    if (output.exists() && !output.delete()) {
                        result.error("VIDEO_NOTE_OUTPUT_UNAVAILABLE", "Unable to prepare the Video Note output.", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val mediaItem = MediaItem.Builder()
                            .setUri(input.absolutePath)
                            .setClippingConfiguration(
                                MediaItem.ClippingConfiguration.Builder()
                                    .setStartPositionMs(startMs)
                                    .setEndPositionMs(endMs)
                                    .build()
                            )
                            .build()
                        val editedItem = EditedMediaItem.Builder(mediaItem).build()
                        val transformer = Transformer.Builder(applicationContext)
                            .setAudioMimeType(MimeTypes.AUDIO_AAC)
                            .setVideoMimeType(MimeTypes.VIDEO_H264)
                            .addListener(object : Transformer.Listener {
                                override fun onCompleted(
                                    composition: Composition,
                                    exportResult: ExportResult
                                ) {
                                    activeVideoNoteTransformers.remove(outputPath)
                                    val saved = File(outputPath)
                                    if (!saved.isFile || saved.length() <= 0L) {
                                        result.error(
                                            "VIDEO_NOTE_TRIM_EMPTY",
                                            "The trimmed Video Note file is empty.",
                                            null
                                        )
                                    } else {
                                        val actualDuration = readVideoDurationMilliseconds(outputPath)
                                        result.success(
                                            mapOf(
                                                "path" to outputPath,
                                                "durationMilliseconds" to
                                                    if (actualDuration > 0L) actualDuration else (endMs - startMs)
                                            )
                                        )
                                    }
                                }

                                override fun onError(
                                    composition: Composition,
                                    exportResult: ExportResult,
                                    exportException: ExportException
                                ) {
                                    activeVideoNoteTransformers.remove(outputPath)
                                    if (File(outputPath).exists()) {
                                        try { File(outputPath).delete() } catch (_: Exception) {}
                                    }
                                    result.error(
                                        "VIDEO_NOTE_TRIM_FAILED",
                                        exportException.message ?: "Unable to trim the Video Note.",
                                        null
                                    )
                                }
                            })
                            .build()
                        activeVideoNoteTransformers[outputPath] = transformer
                        transformer.start(editedItem, outputPath)
                    } catch (error: Exception) {
                        activeVideoNoteTransformers.remove(outputPath)
                        if (output.exists()) {
                            try { output.delete() } catch (_: Exception) {}
                        }
                        result.error(
                            "VIDEO_NOTE_TRIM_START_FAILED",
                            error.message ?: "Unable to start Video Note trimming.",
                            null
                        )
                    }
                }
                else -> result.notImplemented()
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


    private fun readVideoDurationMilliseconds(filePath: String): Long {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(filePath)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }
    }

    private fun extractVideoNotePreview(filePath: String, frameCount: Int): Map<String, Any> {
        val source = File(filePath)
        if (!source.isFile || source.length() <= 0L) {
            throw IOException("The recorded Video Note file is missing.")
        }
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(source.absolutePath)
            val duration = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_DURATION
            )?.toLongOrNull() ?: 0L
            if (duration <= 0L) throw IOException("The Video Note duration is unavailable.")
            val width = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH
            )?.toIntOrNull() ?: 0
            val height = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT
            )?.toIntOrNull() ?: 0
            val frames = ArrayList<ByteArray>()
            for (index in 0 until frameCount) {
                val fraction = if (frameCount <= 1) 0.0 else index.toDouble() / (frameCount - 1)
                val timeUs = ((duration * 1000.0) * fraction).toLong()
                val bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    retriever.getScaledFrameAtTime(
                        timeUs,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                        144,
                        144
                    )
                } else {
                    retriever.getFrameAtTime(
                        timeUs,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                    )
                } ?: continue
                try {
                    val maxSide = 144
                    val scale = minOf(
                        1.0,
                        maxSide.toDouble() / maxOf(bitmap.width, bitmap.height).toDouble()
                    )
                    val frame = if (scale < 1.0) {
                        Bitmap.createScaledBitmap(
                            bitmap,
                            maxOf(1, (bitmap.width * scale).toInt()),
                            maxOf(1, (bitmap.height * scale).toInt()),
                            true
                        )
                    } else bitmap
                    try {
                        val stream = ByteArrayOutputStream()
                        frame.compress(Bitmap.CompressFormat.JPEG, 62, stream)
                        if (stream.size() > 0) frames.add(stream.toByteArray())
                    } finally {
                        if (frame !== bitmap) frame.recycle()
                    }
                } finally {
                    bitmap.recycle()
                }
            }
            if (frames.isEmpty()) throw IOException("No video frames could be decoded.")
            return mapOf(
                "durationMilliseconds" to duration,
                "width" to width,
                "height" to height,
                "frames" to frames
            )
        } finally {
            try { retriever.release() } catch (_: Exception) {}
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

    override fun onDestroy() {
        trimExecutor.shutdown()
        super.onDestroy()
    }
}
