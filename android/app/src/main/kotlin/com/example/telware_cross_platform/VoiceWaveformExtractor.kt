package com.example.telware_cross_platform

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.IOException
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * Decodes a local voice file to PCM and calculates real RMS/peak waveform bins.
 * This is intentionally local-only: it does not read or request API waveform data.
 */
internal object VoiceWaveformExtractor {
    fun extract(filePath: String, requestedSampleCount: Int): List<Double> {
        val input = File(filePath)
        if (!input.isFile || input.length() <= 0L) {
            throw IOException("The voice file is missing or empty.")
        }

        val sampleCount = requestedSampleCount.coerceIn(24, 160)
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var decoderStarted = false
        try {
            extractor.setDataSource(input.absolutePath)
            var audioTrack = -1
            var sourceFormat: MediaFormat? = null
            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrack = index
                    sourceFormat = format
                    break
                }
            }
            if (audioTrack < 0 || sourceFormat == null) {
                throw IOException("No supported audio track was found.")
            }

            val mime = sourceFormat.getString(MediaFormat.KEY_MIME)
                ?: throw IOException("The audio codec is unavailable.")
            var sampleRate = sourceFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channelCount = sourceFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                .coerceIn(1, 8)

            decoder = MediaCodec.createDecoderByType(mime)
            decoder.configure(sourceFormat, null, null, 0)
            decoder.start()
            decoderStarted = true
            extractor.selectTrack(audioTrack)

            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT
            var inputEnded = false
            var outputEnded = false
            var windowFrames = max(1, sampleRate / 100)
            var framesInWindow = 0
            var squareSum = 0.0
            var peakInWindow = 0.0
            val windowLevels = ArrayList<Double>(256)
            val info = MediaCodec.BufferInfo()

            while (!outputEnded) {
                if (!inputEnded) {
                    val inputIndex = decoder.dequeueInputBuffer(10_000)
                    if (inputIndex >= 0) {
                        val inputBuffer = decoder.getInputBuffer(inputIndex)
                            ?: throw IOException("Unable to read an audio decoder input buffer.")
                        inputBuffer.clear()
                        val size = extractor.readSampleData(inputBuffer, 0)
                        if (size < 0) {
                            decoder.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                0L,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputEnded = true
                        } else {
                            val presentationTime = max(0L, extractor.sampleTime)
                            decoder.queueInputBuffer(
                                inputIndex,
                                0,
                                size,
                                presentationTime,
                                extractor.sampleFlags
                            )
                            extractor.advance()
                        }
                    }
                }

                when (val outputIndex = decoder.dequeueOutputBuffer(info, 10_000)) {
                    MediaCodec.INFO_TRY_AGAIN_LATER -> Unit
                    MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val outputFormat = decoder.outputFormat
                        sampleRate = try {
                            outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        } catch (_: Exception) {
                            sampleRate
                        }
                        channelCount = try {
                            outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                                .coerceIn(1, 8)
                        } catch (_: Exception) {
                            channelCount
                        }
                        pcmEncoding = try {
                            outputFormat.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        } catch (_: Exception) {
                            AudioFormat.ENCODING_PCM_16BIT
                        }
                        windowFrames = max(1, sampleRate / 100)
                    }
                    else -> if (outputIndex >= 0) {
                        val endOfStream =
                            info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                        if (info.size > 0) {
                            val outputBuffer = decoder.getOutputBuffer(outputIndex)
                                ?: throw IOException("Unable to read decoded audio samples.")
                            outputBuffer.order(ByteOrder.LITTLE_ENDIAN)
                            outputBuffer.position(info.offset)
                            outputBuffer.limit(info.offset + info.size)

                            val bytesPerSample = when (pcmEncoding) {
                                AudioFormat.ENCODING_PCM_FLOAT -> 4
                                AudioFormat.ENCODING_PCM_8BIT -> 1
                                else -> 2
                            }
                            val bytesPerFrame = bytesPerSample * channelCount

                            while (outputBuffer.remaining() >= bytesPerFrame) {
                                var frameSquareSum = 0.0
                                var framePeak = 0.0
                                repeat(channelCount) {
                                    val decodedValue = when (pcmEncoding) {
                                        AudioFormat.ENCODING_PCM_FLOAT ->
                                            outputBuffer.float.toDouble()
                                        AudioFormat.ENCODING_PCM_8BIT -> {
                                            val unsigned = outputBuffer.get().toInt() and 0xFF
                                            (unsigned - 128).toDouble() / 128.0
                                        }
                                        else ->
                                            outputBuffer.short.toDouble() / 32768.0
                                    }
                                    val value = if (decodedValue.isFinite()) {
                                        decodedValue.coerceIn(-1.0, 1.0)
                                    } else {
                                        0.0
                                    }
                                    val absolute = kotlin.math.abs(value)
                                    frameSquareSum += value * value
                                    framePeak = max(framePeak, absolute)
                                }

                                squareSum += frameSquareSum / channelCount
                                peakInWindow = max(peakInWindow, framePeak)
                                framesInWindow += 1
                                if (framesInWindow >= windowFrames) {
                                    windowLevels.add(
                                        waveformLevel(squareSum, framesInWindow, peakInWindow)
                                    )
                                    framesInWindow = 0
                                    squareSum = 0.0
                                    peakInWindow = 0.0
                                }
                            }
                        }
                        decoder.releaseOutputBuffer(outputIndex, false)
                        if (endOfStream) outputEnded = true
                    }
                }
            }

            if (framesInWindow > 0) {
                windowLevels.add(
                    waveformLevel(squareSum, framesInWindow, peakInWindow)
                )
            }
            if (windowLevels.isEmpty()) {
                throw IOException("The audio decoder produced no PCM frames.")
            }
            return normalizeAndResample(windowLevels, sampleCount)
        } finally {
            if (decoderStarted) {
                try {
                    decoder?.stop()
                } catch (_: Exception) {
                }
            }
            try {
                decoder?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun waveformLevel(squareSum: Double, frameCount: Int, peak: Double): Double {
        val rms = sqrt(squareSum / max(1, frameCount))
        return (rms * 0.78 + peak * 0.22).coerceIn(0.0, 1.0)
    }

    private fun normalizeAndResample(
        windows: List<Double>,
        sampleCount: Int
    ): List<Double> {
        val sorted = windows.sorted()
        val percentileIndex = ((sorted.size - 1) * 0.92).toInt()
        var scale = sorted[percentileIndex]
        if (scale < 0.0001) scale = sorted.last()
        if (scale < 0.0001) return List(sampleCount) { 0.0 }

        return List(sampleCount) { index ->
            val start = (index.toLong() * windows.size / sampleCount).toInt()
            val end = max(
                start + 1,
                ((index + 1L) * windows.size / sampleCount).toInt()
            ).coerceAtMost(windows.size)
            var sum = 0.0
            var peak = 0.0
            for (cursor in start until end) {
                val value = windows[cursor]
                sum += value
                peak = max(peak, value)
            }
            val average = sum / max(1, end - start)
            val combined = average * 0.65 + peak * 0.35
            (combined / scale).coerceIn(0.0, 1.0).pow(0.72)
        }
    }
}
