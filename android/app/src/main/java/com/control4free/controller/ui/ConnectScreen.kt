package com.control4free.controller.ui

import android.Manifest
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.control4free.controller.AppController
import com.control4free.controller.Discovery
import com.control4free.controller.PS4Client
import com.control4free.controller.Prefs
import com.control4free.controller.WhatsNew
import com.control4free.controller.tr
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import java.util.concurrent.Executors

private const val HOST_KEY = "ps4host"

fun Context.findActivity(): ComponentActivity? {
    var c: Context? = this
    while (c is ContextWrapper) {
        if (c is ComponentActivity) return c
        c = c.baseContext
    }
    return null
}

/** Accepts "192.168.1.20", "192.168.1.20:4264" or "http://192.168.1.20:4264/" and returns "ip:port". */
fun normalizeHost(raw: String): String? {
    var text = raw.trim()
    for (prefix in listOf("http://", "https://")) {
        if (text.lowercase().startsWith(prefix)) text = text.substring(prefix.length)
    }
    val slash = text.indexOf('/')
    if (slash >= 0) text = text.substring(0, slash)
    val parts = text.split(":")
    if (parts.isEmpty() || parts.size > 2) return null
    val octets = parts[0].split(".")
    if (octets.size != 4) return null
    for (o in octets) {
        if (o.isEmpty() || o.length > 3) return null
        val n = o.toIntOrNull() ?: return null
        if (n < 0 || n > 255) return null
    }
    val port = if (parts.size == 2) parts[1] else Discovery.port.toString()
    val number = port.toIntOrNull() ?: return null
    if (number <= 0 || number >= 65536) return null
    return "${parts[0]}:$number"
}

@Composable
fun ConnectScreen(app: AppController, autoConnect: Boolean) {
    val ctx = LocalContext.current
    val client = app.client

    var host by remember { mutableStateOf(Prefs.string(HOST_KEY) ?: "") }
    // First start after an update: what is new. Then, quietly, is there a newer release?
    var whatsNew by remember { mutableStateOf(WhatsNew.shouldShow()) }
    val updates = remember { UpdateState() }
    LaunchedEffect(Unit) { updates.autoCheck() }
    var status by remember { mutableStateOf("") }
    var statusColor by remember { mutableStateOf(Theme.warning) }
    var spinning by remember { mutableStateOf(false) }
    var connectEnabled by remember { mutableStateOf(true) }
    var findEnabled by remember { mutableStateOf(true) }
    var testEnabled by remember { mutableStateOf(true) }
    var showScanner by remember { mutableStateOf(false) }
    var cameraAlert by remember { mutableStateOf(false) }

    fun connect(to: String) {
        Prefs.putString(HOST_KEY, to)
        statusColor = Color.White.copy(alpha = 0.8f)
        status = tr("Подключаюсь к $to…", "Connecting to $to…")
        spinning = true
        connectEnabled = false
        client.onState = { state ->
            when (state) {
                is PS4Client.State.Connected -> app.showPads()
                is PS4Client.State.Failed -> {
                    spinning = false
                    connectEnabled = true
                    statusColor = Theme.warning
                    status = state.message
                }
                else -> {}
            }
        }
        client.connect(to)
    }

    fun connectTapped() {
        val h = normalizeHost(host)
        if (h == null) {
            statusColor = Theme.warning
            status = tr("Нужен IP-адрес вида 192.168.1.20. PS4 не принимает имена, только IP.",
                "Enter an IP address like 192.168.1.20. The PS4 only accepts an IP, not a name.")
            return
        }
        connect(h)
    }

    fun findTapped() {
        statusColor = Color.White.copy(alpha = 0.8f)
        status = tr("Ищу PS4…", "Looking for your PS4…")
        spinning = true
        findEnabled = false
        Discovery.scan { found ->
            spinning = false
            findEnabled = true
            if (found != null) {
                host = found
                connect(found)
            } else {
                statusColor = Theme.warning
                status = tr("PS4 не найдена. Проверьте, что Control4Free запущен на консоли, а телефон в той же Wi-Fi сети, или введите адрес вручную.",
                    "No PS4 found. Make sure Control4Free is running on the console and the phone is on the same Wi-Fi, or type the address.")
            }
        }
    }

    fun testTapped() {
        val h = normalizeHost(host)
        if (h == null) {
            statusColor = Theme.warning
            status = tr("Введите IP-адрес PS4", "Enter PS4 IP address")
            return
        }
        statusColor = Color.White.copy(alpha = 0.8f)
        status = tr("Проверяю соединение…", "Testing connection…")
        testEnabled = false
        client.testConnection(h) { success, message ->
            testEnabled = true
            statusColor = if (success) Theme.systemGreen else Theme.warning
            // Also try to get status via control channel to verify WebRTC works
            status = if (success) message + " — " + tr("Попробуйте подключиться", "Try connecting") else message
        }
    }

    fun handleScanned(text: String) {
        // The QR code contains a URL like "http://192.168.1.20:4264/"
        val h = normalizeHost(text)
        if (h != null) {
            host = h
            connect(h)
        } else {
            statusColor = Theme.warning
            status = tr("QR-код не содержит адрес PS4", "QR code doesn't contain a PS4 address")
        }
    }

    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) showScanner = true
        else {
            statusColor = Theme.warning
            status = tr("Доступ к камере нужен для сканирования QR-кода", "Camera access is required to scan QR code")
        }
    }

    fun scanTapped() {
        val granted = ContextCompat.checkSelfPermission(ctx, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            showScanner = true
            return
        }
        val activity = ctx.findActivity()
        val askedBefore = Prefs.bool("cameraAsked")
        if (askedBefore && activity != null && !ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.CAMERA)) {
            cameraAlert = true
        } else {
            Prefs.putBool("cameraAsked", true)
            permission.launch(Manifest.permission.CAMERA)
        }
    }

    LaunchedEffect(Unit) {
        val saved = Prefs.string(HOST_KEY)
        if (autoConnect && Prefs.bool("autoConnect", true) && !saved.isNullOrEmpty()) connect(saved)
    }

    Column(Modifier.fillMaxSize()) {
        // Top bar with Settings and Preview buttons
        Row(Modifier.fillMaxWidth().height(50.dp).padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            TopPill("⚙ " + tr("Настройки", "Settings")) { app.showSettings() }
            Spacer(Modifier.weight(1f))
            TopPill(tr("Геймпад", "Gamepad") + " 🎮") { app.showPreview() }
        }

        Column(Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(
                Modifier.widthIn(max = 468.dp).fillMaxWidth().padding(horizontal = 24.dp, vertical = 20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text("Control4Free", color = Color.White, fontSize = 30.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                Text(
                    tr("Введите IP-адрес PS4 (его показывает приложение Control4Free на консоли) или найдите её автоматически.",
                        "Enter the PS4's IP address (shown by the Control4Free app on the console) or let the app find it."),
                    color = Color.White.copy(alpha = 0.7f), fontSize = 15.sp, textAlign = TextAlign.Center,
                )

                BasicTextField(
                    value = host,
                    onValueChange = { host = it },
                    singleLine = true,
                    textStyle = TextStyle(color = Color.White, fontSize = 20.sp, fontFamily = FontFamily.Monospace, textAlign = TextAlign.Center),
                    cursorBrush = SolidColor(Color.White),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
                    keyboardActions = KeyboardActions(onGo = { connectTapped() }),
                    modifier = Modifier.fillMaxWidth(),
                    decorationBox = { inner ->
                        val shape = RoundedCornerShape(8.dp)
                        Box(
                            Modifier.fillMaxWidth().height(48.dp).clip(shape)
                                .background(Color.White.copy(alpha = 0.1f))
                                .border(1.dp, Color.White.copy(alpha = 0.2f), shape)
                                .padding(horizontal = 12.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (host.isEmpty()) {
                                Text("192.168.1.20", color = Color.White.copy(alpha = 0.35f), fontSize = 20.sp, fontFamily = FontFamily.Monospace)
                            }
                            inner()
                        }
                    },
                )

                C4Button(tr("Подключиться", "Connect"), onClick = { connectTapped() }, filled = true, enabled = connectEnabled, modifier = Modifier.fillMaxWidth())
                C4Button(tr("Найти PS4 в сети", "Find my PS4"), onClick = { findTapped() }, enabled = findEnabled, modifier = Modifier.fillMaxWidth())
                C4Button(tr("Сканировать QR-код на PS4", "Scan QR code on PS4") + " 📷", onClick = { scanTapped() }, filled = true, modifier = Modifier.fillMaxWidth())
                C4Button(tr("Проверить соединение", "Test Connection") + " 🔍", onClick = { testTapped() }, enabled = testEnabled, modifier = Modifier.fillMaxWidth())
                if (spinning) C4Spinner(Modifier.height(24.dp))
                Text(status, color = statusColor, fontSize = 14.sp, textAlign = TextAlign.Center)
            }
        }
    }

    if (showScanner) {
        QRScannerDialog(onResult = { showScanner = false; handleScanned(it) }, onClose = { showScanner = false })
    }
    if (whatsNew) WhatsNewDialog(onDone = { whatsNew = false })
    else UpdateUi(updates, ctx)
    if (cameraAlert) {
        AlertList(
            title = tr("Нет доступа к камере", "No Camera Access"),
            message = tr("Разрешите доступ к камере в Настройках, чтобы сканировать QR-код", "Allow camera access in Settings to scan QR codes"),
            actions = listOf(
                AlertAction(tr("Открыть настройки", "Open Settings")) {
                    ctx.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", ctx.packageName, null)))
                },
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
            ),
            onDismiss = { cameraAlert = false },
        )
    }
}

@Composable
private fun TopPill(text: String, onClick: () -> Unit) {
    Box(
        Modifier.clip(RoundedCornerShape(10.dp)).background(Color.White.copy(alpha = 0.1f)).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 8.dp),
    ) {
        Text(text, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}

/** Full-screen QR code scanner (CameraX + ML Kit). */
@Composable
fun QRScannerDialog(onResult: (String) -> Unit, onClose: () -> Unit) {
    val ctx = LocalContext.current
    val activity = ctx.findActivity()
    val previewView = remember { PreviewView(ctx) }
    var camera by remember { mutableStateOf<Camera?>(null) }
    var torchOn by remember { mutableStateOf(false) }

    DisposableEffect(Unit) {
        val executor = Executors.newSingleThreadExecutor()
        val scanner = BarcodeScanning.getClient(
            BarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        )
        val providerFuture = ProcessCameraProvider.getInstance(ctx)
        var delivered = false
        val main = Handler(Looper.getMainLooper())
        providerFuture.addListener({
            try {
                val provider = providerFuture.get()
                val preview = Preview.Builder().build().also { it.setSurfaceProvider(previewView.surfaceProvider) }
                val analysis = ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
                analysis.setAnalyzer(executor) { proxy ->
                    analyze(proxy, scanner) { text ->
                        if (!delivered) {
                            delivered = true
                            main.post { onResult(text) }
                        }
                    }
                }
                provider.unbindAll()
                if (activity != null) {
                    camera = provider.bindToLifecycle(activity, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
                }
            } catch (e: Exception) {
                // No camera available
            }
        }, ContextCompat.getMainExecutor(ctx))
        onDispose {
            try { providerFuture.get().unbindAll() } catch (e: Exception) { /* ignore */ }
            executor.shutdown()
            scanner.close()
        }
    }

    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            AndroidView(factory = { previewView }, modifier = Modifier.fillMaxSize())

            Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(16.dp)) {
                // Torch button
                Box(
                    Modifier.align(Alignment.TopStart).clip(RoundedCornerShape(12.dp)).background(Color.Black.copy(alpha = 0.5f))
                        .clickable {
                            torchOn = !torchOn
                            camera?.cameraControl?.enableTorch(torchOn)
                        }.padding(horizontal = 16.dp, vertical = 8.dp),
                ) { Text("🔦", fontSize = 24.sp) }

                // Close button
                Box(
                    Modifier.align(Alignment.TopEnd).clip(RoundedCornerShape(12.dp)).background(Color.Black.copy(alpha = 0.5f))
                        .clickable(onClick = onClose).padding(horizontal = 24.dp, vertical = 12.dp),
                ) { Text(tr("Закрыть", "Close"), color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Medium) }
            }

            // Scanning area indicator and hint
            Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(
                    Modifier.fillMaxWidth(0.7f).aspectRatio(1f)
                        .border(2.dp, Theme.systemGreen, RoundedCornerShape(12.dp))
                )
                Spacer(Modifier.height(24.dp))
                Text(
                    tr("Наведите камеру на QR-код на экране PS4", "Point camera at QR code on PS4 screen"),
                    color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 32.dp),
                )
            }
        }
    }
}

@androidx.annotation.OptIn(ExperimentalGetImage::class)
private fun analyze(proxy: ImageProxy, scanner: BarcodeScanner, onText: (String) -> Unit) {
    val media = proxy.image
    if (media == null) {
        proxy.close()
        return
    }
    val image = InputImage.fromMediaImage(media, proxy.imageInfo.rotationDegrees)
    scanner.process(image)
        .addOnSuccessListener { codes ->
            val raw = codes.firstOrNull { it.rawValue != null }?.rawValue
            if (raw != null) onText(raw)
        }
        .addOnCompleteListener { proxy.close() }
}
