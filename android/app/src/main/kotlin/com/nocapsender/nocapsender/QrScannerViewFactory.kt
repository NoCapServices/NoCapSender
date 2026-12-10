package com.nocapsender.nocapsender

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.concurrent.Executors

/**
 * PlatformView factory providing a 100% offline CameraX + ZXing QR scanner view
 * (`com.nocapsender/qr_scanner`) without Google Play Services dependencies.
 */
class QrScannerViewFactory(
    private val activity: Activity,
    private val bridgeProvider: () -> PlatformBridgeHandler?,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return QrScannerPlatformView(context, activity, bridgeProvider)
    }
}

private class QrScannerPlatformView(
    private val context: Context,
    private val activity: Activity,
    private val bridgeProvider: () -> PlatformBridgeHandler?,
) : PlatformView {

    private val rootView = FrameLayout(context).apply {
        layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
        )
        setBackgroundColor(Color.BLACK)
    }

    private val previewView = PreviewView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
        )
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
    }

    private val permissionNotice = TextView(context).apply {
        text = "Allow camera permission to scan NoCapSender QR codes."
        setTextColor(Color.WHITE)
        textSize = 13f
        gravity = Gravity.CENTER
        setPadding(32, 32, 32, 32)
        visibility = View.GONE
    }

    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val qrReader = MultiFormatReader().apply {
        setHints(
            mapOf(
                DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE),
                DecodeHintType.TRY_HARDER to true,
            ),
        )
    }

    private var cameraProvider: ProcessCameraProvider? = null
    private var lastDetectedCode: String? = null
    private var lastDetectedAtMs: Long = 0L
    private var disposed = false

    init {
        rootView.addView(previewView)
        rootView.addView(
            permissionNotice,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        ensurePermissionAndStartCamera()
    }

    override fun getView(): View = rootView

    override fun dispose() {
        disposed = true
        bridgeProvider()?.setCameraPermissionCallback(null)
        mainHandler.post {
            try {
                cameraProvider?.unbindAll()
            } catch (_: Throwable) {
            }
        }
        analysisExecutor.shutdownNow()
    }

    private fun ensurePermissionAndStartCamera() {
        val granted = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED

        if (granted) {
            permissionNotice.visibility = View.GONE
            previewView.visibility = View.VISIBLE
            startCamera()
            return
        }

        permissionNotice.visibility = View.VISIBLE
        previewView.visibility = View.GONE
        bridgeProvider()?.setCameraPermissionCallback { grantedNow ->
            if (disposed) return@setCameraPermissionCallback
            mainHandler.post {
                if (grantedNow) {
                    permissionNotice.visibility = View.GONE
                    previewView.visibility = View.VISIBLE
                    startCamera()
                } else {
                    permissionNotice.text =
                        "Camera permission denied. Enable Camera in App Settings or paste the QR payload below."
                }
            }
        }
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.CAMERA),
            PlatformBridgeHandler.CAMERA_PERMISSION_REQUEST_CODE,
        )
    }

    private fun startCamera() {
        val lifecycleOwner = activity as? LifecycleOwner ?: return
        val providerFuture = ProcessCameraProvider.getInstance(context)
        providerFuture.addListener(
            {
                if (disposed) return@addListener
                try {
                    val provider = providerFuture.get()
                    cameraProvider = provider

                    val preview = Preview.Builder().build().also {
                        it.surfaceProvider = previewView.surfaceProvider
                    }

                    val analysis = ImageAnalysis.Builder()
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build()
                        .also {
                            it.setAnalyzer(analysisExecutor) { image ->
                                analyzeFrame(image)
                            }
                        }

                    provider.unbindAll()
                    provider.bindToLifecycle(
                        lifecycleOwner,
                        CameraSelector.DEFAULT_BACK_CAMERA,
                        preview,
                        analysis,
                    )
                } catch (_: Throwable) {
                    mainHandler.post {
                        permissionNotice.text = "Unable to start camera preview."
                        permissionNotice.visibility = View.VISIBLE
                    }
                }
            },
            ContextCompat.getMainExecutor(context),
        )
    }

    private fun analyzeFrame(image: ImageProxy) {
        try {
            if (disposed) return
            val yPlane = image.planes.firstOrNull() ?: return
            val buffer = yPlane.buffer
            val ySize = buffer.remaining()
            val yBytes = ByteArray(ySize)
            buffer.get(yBytes)

            val source = PlanarYUVLuminanceSource(
                yBytes,
                yPlane.rowStride,
                image.height,
                0,
                0,
                image.width,
                image.height,
                false,
            )

            val result = try {
                qrReader.decodeWithState(BinaryBitmap(HybridBinarizer(source)))
            } catch (_: Throwable) {
                try {
                    qrReader.decodeWithState(BinaryBitmap(HybridBinarizer(source.invert())))
                } catch (_: Throwable) {
                    null
                }
            } finally {
                qrReader.reset()
            }

            val code = result?.text?.trim()
            if (!code.isNullOrEmpty()) {
                val now = System.currentTimeMillis()
                if (code != lastDetectedCode || (now - lastDetectedAtMs) > 2000L) {
                    lastDetectedCode = code
                    lastDetectedAtMs = now
                    bridgeProvider()?.emitQrScanned(code)
                }
            }
        } catch (_: Throwable) {
        } finally {
            image.close()
        }
    }
}
