package com.example.telware_cross_platform

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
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
