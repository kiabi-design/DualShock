package com.control4free.presentation.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.insert.koin.androidx.compose.koinViewModel
import com.control4free.domain.repository.InputRepository

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    viewModel: SettingsViewModel = koinViewModel(),
    onNavigateBack: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Настройки") },
                navigationIcon = { IconButton(onClick = onNavigateBack) { Icon(Icons.Default.ArrowBack, contentDescription = "") } },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background
                )
            )
        },
        containerColor = MaterialTheme.colorScheme.background
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp)
        ) {
            // Connection section
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text("Подключение", style = MaterialTheme.typography.titleMedium)
                    Spacer(modifier = Modifier.height(12.dp))

                    OutlinedTextField(
                        value = uiState.host,
                        onValueChange = { newHost -> viewModel.onHostChanged(newHost) },
                        label = { Text("IP:порт PS4") },
                        placeholder = { Text("192.168.1.20:4264") },
                        modifier = Modifier.fillMaxWidth()
                    )

                    Spacer(modifier = Modifier.height(12.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Button(onClick = { viewModel.onSaveHost() }) { Text("Сохранить") }
                        OutlinedButton(onClick = { viewModel.onTestConnection() }) { Text("Проверить 🔍") }
                        OutlinedButton(onClick = { viewModel.onGenerateQr() }) { Text("QR-код") }
                    }

                    uiState.rtt?.let { rttValue ->
                        Text("Пинг: $rttValue мс", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }

            // Devices section
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text("Устройства ввода", style = MaterialTheme.typography.titleMedium)
                    Spacer(modifier = Modifier.height(12.dp))

                    Row(modifier = Modifier.fillMaxWidth()) {
                        DeviceStatusChip("🎮 Геймпад", uiState.hasGamepad, Modifier.weight(1f))
                        DeviceStatusChip("⌨ Клавиатура", uiState.hasKeyboard, Modifier.weight(1f))
                        DeviceStatusChip("🖱 Мышь", uiState.hasMouse, Modifier.weight(1f))
                    }
                }
            }

            // Gyro steering section
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Row(modifier = Modifier.fillMaxWidth()) {
                        Text("Гиро-руль (наклон телефона → левый стик)")
                        Switch(checked = uiState.gyroEnabled, onCheckedChange = { enabled -> viewModel.onGyroEnabledChanged(enabled) })
                    }
                    if (uiState.gyroEnabled) {
                        Spacer(modifier = Modifier.height(8.dp))
                        SliderRow("Чувствительность", uiState.gyroSensitivity, 0.1, 3.0) { value -> viewModel.onGyroSensitivityChanged(value) }
                        SliderRow("Мёртвая зона", uiState.gyroDeadzone, 0.0, 0.3) { value -> viewModel.onGyroDeadzoneChanged(value) }
                        SliderRow("Сглаживание", uiState.gyroSmoothing, 0.0, 0.99) { value -> viewModel.onGyroSmoothingChanged(value) }
                        Button(onClick = { viewModel.onCalibrateGyro() }) { Text("Калибровать ноль") }
                    }
                }
            }

            // Mouse mode section
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text("Режим мыши", style = MaterialTheme.typography.titleMedium)
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            RadioButton(
                                selected = uiState.mouseMode == InputRepository.MouseMode.SHOOTER,
                                onClick = { viewModel.onMouseModeChanged(InputRepository.MouseMode.SHOOTER) },
                                interactionSource = remember { MutableInteractionSource() }
                            )
                            Text("Shooter (LMB=R2, RMB=L2)")
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            RadioButton(
                                selected = uiState.mouseMode == InputRepository.MouseMode.RACING,
                                onClick = { viewModel.onMouseModeChanged(InputRepository.MouseMode.RACING) },
                                interactionSource = remember { MutableInteractionSource() }
                            )
                            Text("Racing (только правый стик)")
                        }
                    }
                }
            }

            // Haptics
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Row(modifier = Modifier.fillMaxWidth()) {
                        Text("Вибрация на нажатиях кнопок")
                        Switch(checked = uiState.tapHaptics, onCheckedChange = { enabled -> viewModel.onTapHapticsChanged(enabled) })
                    }
                }
            }

            // Global opacity
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text("Прозрачность кнопок: ${(uiState.globalOpacity * 100).toInt()}%", style = MaterialTheme.typography.titleMedium)
                    Slider(
                        value = uiState.globalOpacity,
                        onValueChange = { value -> viewModel.onGlobalOpacityChanged(value) },
                        valueRange = 0f..1f,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }

            // Language
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text("Язык приложения", style = MaterialTheme.typography.titleMedium)
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            RadioButton(
                                selected = uiState.appLanguage == null,
                                onClick = { viewModel.onLanguageChanged(null) },
                                interactionSource = remember { MutableInteractionSource() }
                            )
                            Text("Системный")
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            RadioButton(
                                selected = uiState.appLanguage == "ru",
                                onClick = { viewModel.onLanguageChanged("ru") },
                                interactionSource = remember { MutableInteractionSource() }
                            )
                            Text("Русский")
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            RadioButton(
                                selected = uiState.appLanguage == "en",
                                onClick = { viewModel.onLanguageChanged("en") },
                                interactionSource = remember { MutableInteractionSource() }
                            )
                            Text("English")
                        }
                    }
                }
            }

            // Reset buttons
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text("Сброс настроек", style = MaterialTheme.typography.titleMedium)
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        OutlinedButton(onClick = { viewModel.onResetLayout() }) { Text("Сбросить раскладку") }
                        OutlinedButton(onClick = { viewModel.onResetKeyMapping() }) { Text("Сбросить клавиши") }
                    }
                }
            }
        }
    }
}

@Composable
fun DeviceStatusChip(label: String, connected: Boolean, modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .padding(12.dp)
            .background(
                if (connected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainer,
                RoundedCornerShape(12.dp)
            )
            .fillMaxWidth()
    ) {
        Text(
            text = label,
            color = if (connected) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )
    }
}

@Composable
fun SliderRow(label: String, value: Double, min: Double, max: Double, onChange: (Double) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(text = "$label: ${String.format("%.2f", value)}", modifier = Modifier.weight(1f))
        Slider(
            value = value.toFloat(),
            onValueChange = { onChange(it.toDouble()) },
            valueRange = min.toFloat()..max.toFloat(),
            modifier = Modifier.width(200.dp)
        )
    }
}