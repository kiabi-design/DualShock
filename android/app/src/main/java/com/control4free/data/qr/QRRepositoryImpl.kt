package com.control4free.data.qr

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import com.control4free.domain.repository.QRRepository
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.MultiFormatWriter
import com.google.zxing.common.BitMatrix
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.tasks.await

/**
 * QR Repository implementation using ML Kit for scanning and ZXing for generation.
 * Matches iOS ConnectViewController QR functionality.
 */
class QRRepositoryImpl(private val context: Context) : QRRepository {

    private val scanner: BarcodeScanner = BarcodeScanning.getClient()
    private val writer = MultiFormatWriter()

    override suspend fun scan(): Result<String> = withContext(Dispatchers.IO) {
        // This would be called from QRScannerActivity which handles camera
        // The actual scanning is done in the activity, this just provides the scanner
        Result.success("")
    }

    /**
     * Scans a bitmap for QR codes. Called from QRScannerActivity.
     */
    suspend fun scanBitmap(bitmap: Bitmap): Result<String> = withContext(Dispatchers.IO) {
        val image = InputImage.fromBitmap(bitmap, 0)
        return@withContext try {
            val result = scanner.process(image).await()
            for (barcode in result) {
                if (barcode.valueType == Barcode.TYPE_URL || barcode.rawValue != null) {
                    Result.success(barcode.rawValue ?: barcode.displayValue ?: "")
                }
            }
            Result.failure(Exception("No QR code found"))
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    override fun generateQRCode(url: String): Result<Bitmap> {
        return try {
            val hints = java.util.EnumMap<EncodeHintType, Any>(EncodeHintType::class.java)
            hints[EncodeHintType.ERROR_CORRECTION] = ErrorCorrectionLevel.M
            hints[EncodeHintType.MARGIN] = 1

            val bitMatrix: BitMatrix = writer.encode(url, BarcodeFormat.QR_CODE, 400, 400, hints)
            val width = bitMatrix.width
            val height = bitMatrix.height
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)

            for (x in 0 until width) {
                for (y in 0 until height) {
                    bitmap.setPixel(x, y, if (bitMatrix[x, y]) Color.BLACK else Color.WHITE)
                }
            }
            Result.success(bitmap)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    fun shutdown() {
        scanner.close()
    }
}