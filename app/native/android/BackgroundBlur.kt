package za.co.k53guru.k53_guru

import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoFrame
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Blurs everything behind the person on camera.
 *
 * ML Kit selfie segmentation finds the person (on a background thread, on the
 * newest frame whenever it is free). Every frame is then mixed: the person stays
 * sharp, the background comes from a heavily downscaled, smoothed copy.
 * Any error passes the original frame through, so the call never breaks.
 */
class BackgroundBlur : LocalVideoTrack.ExternalVideoFrameProcessing {
    private val segmenter = Segmentation.getClient(
        SelfieSegmenterOptions.Builder().setDetectorMode(SelfieSegmenterOptions.STREAM_MODE).build()
    )
    private val executor = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean(false)

    @Volatile private var closed = false

    // Latest person mask, already mapped to frame coordinates on a coarse grid.
    @Volatile private var grid: FloatArray? = null
    @Volatile private var gridW = 0
    @Volatile private var gridH = 0
    @Volatile private var gridFrameW = 0
    @Volatile private var gridFrameH = 0

    fun close() {
        closed = true
        executor.shutdown()
        try { segmenter.close() } catch (_: Throwable) {}
    }

    override fun onFrame(frame: VideoFrame): VideoFrame {
        if (closed) return frame
        return try { blur(frame) } catch (_: Throwable) { frame }
    }

    private fun blur(frame: VideoFrame): VideoFrame {
        val src = frame.buffer.toI420() ?: return frame
        try {
            val w = src.width
            val h = src.height
            val y = plane(src.dataY, src.strideY, w, h)
            val cw = (w + 1) / 2
            val ch = (h + 1) / 2
            val u = plane(src.dataU, src.strideU, cw, ch)
            val v = plane(src.dataV, src.strideV, cw, ch)

            if (busy.compareAndSet(false, true)) {
                val nv21 = nv21(y, u, v, w, h)
                val rotation = frame.rotation
                executor.execute { segment(nv21, w, h, rotation) }
            }
            val g = grid
            if (g == null || gridFrameW != w || gridFrameH != h) return frame

            val out = JavaI420Buffer.allocate(w, h)
            mix(y, w, h, 1, g, out.dataY, out.strideY)
            mix(u, cw, ch, 2, g, out.dataU, out.strideU)
            mix(v, cw, ch, 2, g, out.dataV, out.strideV)
            return VideoFrame(out, frame.rotation, frame.timestampNs)
        } finally {
            src.release()
        }
    }

    private fun segment(nv21: ByteArray, w: Int, h: Int, rotation: Int) {
        try {
            if (closed) return
            val image = InputImage.fromByteArray(nv21, w, h, rotation, InputImage.IMAGE_FORMAT_NV21)
            val mask = Tasks.await(segmenter.process(image))
            val mw = mask.width
            val mh = mask.height
            val buf = mask.buffer
            buf.rewind()
            val conf = FloatArray(mw * mh)
            buf.asFloatBuffer().get(conf)
            // Map the mask onto a 4x4-pixel grid in frame coordinates. If the mask
            // comes back upright (rotated), turn frame coordinates the same way.
            val sameSpace = mw == w && mh == h
            val gw = (w + 3) / 4
            val gh = (h + 3) / 4
            val out = FloatArray(gw * gh)
            for (gy in 0 until gh) {
                val fy = minOf(h - 1, gy * 4 + 2)
                for (gx in 0 until gw) {
                    val fx = minOf(w - 1, gx * 4 + 2)
                    var mx: Int
                    var my: Int
                    if (sameSpace) {
                        mx = fx; my = fy
                    } else when (rotation) {
                        90 -> { mx = h - 1 - fy; my = fx }
                        270 -> { mx = fy; my = w - 1 - fx }
                        180 -> { mx = w - 1 - fx; my = h - 1 - fy }
                        else -> { mx = fx; my = fy }
                    }
                    // Scale in case the mask is a different size.
                    val sx = if (sameSpace || rotation == 0 || rotation == 180) w else h
                    val sy = if (sameSpace || rotation == 0 || rotation == 180) h else w
                    mx = (mx.toLong() * mw / sx).toInt().coerceIn(0, mw - 1)
                    my = (my.toLong() * mh / sy).toInt().coerceIn(0, mh - 1)
                    out[gy * gw + gx] = conf[my * mw + mx]
                }
            }
            grid = out
            gridW = gw
            gridH = gh
            gridFrameW = w
            gridFrameH = h
        } catch (_: Throwable) {
        } finally {
            busy.set(false)
        }
    }

    /** Copies a plane into a tight array (no row padding). */
    private fun plane(data: ByteBuffer, stride: Int, w: Int, h: Int): ByteArray {
        val out = ByteArray(w * h)
        val d = data.duplicate()
        for (r in 0 until h) {
            d.position(r * stride)
            d.get(out, r * w, w)
        }
        return out
    }

    private fun nv21(y: ByteArray, u: ByteArray, v: ByteArray, w: Int, h: Int): ByteArray {
        val cw = (w + 1) / 2
        val ch = (h + 1) / 2
        val out = ByteArray(w * h + cw * ch * 2)
        System.arraycopy(y, 0, out, 0, w * h)
        var o = w * h
        for (i in 0 until cw * ch) {
            out[o++] = v[i]
            out[o++] = u[i]
        }
        return out
    }

    /**
     * Writes one plane: person pixels from [src], background from a blurred copy.
     * [scale] is 1 for luma and 2 for chroma (half resolution).
     */
    private fun mix(src: ByteArray, w: Int, h: Int, scale: Int, g: FloatArray, dst: ByteBuffer, dstStride: Int) {
        val f = 16 / scale // downscale factor for the blurred copy
        val sw = maxOf(1, w / f)
        val sh = maxOf(1, h / f)
        // Downscale by averaging blocks.
        val small = FloatArray(sw * sh)
        for (sy in 0 until sh) for (sx in 0 until sw) {
            var sum = 0
            var n = 0
            val y0 = sy * f
            val x0 = sx * f
            var yy = y0
            while (yy < minOf(h, y0 + f)) {
                var xx = x0
                val row = yy * w
                while (xx < minOf(w, x0 + f)) {
                    sum += src[row + xx].toInt() and 0xFF
                    n++
                    xx += 2
                }
                yy += 2
            }
            small[sy * sw + sx] = if (n == 0) 128f else sum.toFloat() / n
        }
        // Soften it further with a 3x3 box blur.
        val soft = FloatArray(sw * sh)
        for (sy in 0 until sh) for (sx in 0 until sw) {
            var sum = 0f
            var n = 0
            for (dy in -1..1) for (dx in -1..1) {
                val px = sx + dx
                val py = sy + dy
                if (px in 0 until sw && py in 0 until sh) {
                    sum += small[py * sw + px]; n++
                }
            }
            soft[sy * sw + sx] = sum / n
        }
        val gw = gridW
        val row = ByteArray(w)
        for (yy in 0 until h) {
            val gy = minOf(gridH - 1, (yy * scale) / 4)
            val fy = (yy.toFloat() / f - 0.5f).coerceIn(0f, (sh - 1).toFloat())
            val y0 = fy.toInt()
            val y1 = minOf(sh - 1, y0 + 1)
            val ty = fy - y0
            for (xx in 0 until w) {
                val orig = src[yy * w + xx].toInt() and 0xFF
                val gx = minOf(gw - 1, (xx * scale) / 4)
                val m = g[gy * gw + gx]
                if (m >= 0.95f) {
                    row[xx] = orig.toByte()
                    continue
                }
                val fx = (xx.toFloat() / f - 0.5f).coerceIn(0f, (sw - 1).toFloat())
                val x0 = fx.toInt()
                val x1 = minOf(sw - 1, x0 + 1)
                val tx = fx - x0
                val top = soft[y0 * sw + x0] * (1 - tx) + soft[y0 * sw + x1] * tx
                val bottom = soft[y1 * sw + x0] * (1 - tx) + soft[y1 * sw + x1] * tx
                val bg = top * (1 - ty) + bottom * ty
                row[xx] = (orig * m + bg * (1 - m)).toInt().coerceIn(0, 255).toByte()
            }
            dst.position(yy * dstStride)
            dst.put(row, 0, w)
        }
    }
}
