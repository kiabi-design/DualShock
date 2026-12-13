package com.control4free.presentation.connect

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.insert.koin.androidx.compose.koinViewModel
import com.control4free.R
import com.control4free.domain.model.ClientState
import com.control4free.presentation.connect.ConnectUiState

@Composable
fun ConnectScreen(
    viewModel: ConnectViewModel = koinViewModel(),
    onNavigateToController: () -> Unit,
    onNavigateToSettings: () -> Unit,
    onNavigateToPreview: () -> Unit
) {
    val context = LocalContext.current
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    val hostText = remember { mutableStateOf("") }

    // Capture uiState for smart cast
    val currentUiState = uiState

    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.fillMaxSize(),
            color = MaterialTheme.colorScheme.background
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(24.dp)
                    .statusBarsPadding()
                    .navigationBarsPadding(),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                // Top bar
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    TextButton(onClick = onNavigateToSettings) {
                        Text("⚙ Настройки", fontWeight = FontWeight.Medium)
                    }
                    TextButton(onClick = onNavigateToPreview) {
                        Text("Геймпад 🎮", fontWeight = FontWeight.Medium)
                    }
                }

                Spacer(modifier = Modifier.height(32.dp))

                // Title
                Text(
                    text = "Control4Free",
                    fontSize = 30.sp,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onBackground
                )

                Spacer(modifier = Modifier.height(16.dp))

                // Hint
                Text(
                    text = "Введите IP-адрес PS4 (его показывает приложение Control4Free на консоли) или найдите её автоматически.",
                    fontSize = 15.sp,
                    color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.7f),
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth()
                )

                Spacer(modifier = Modifier.height(24.dp))

                // Host input
                OutlinedTextField(
                    value = hostText.value,
                    onValueChange = { hostText.value = it },
                    label = { Text("192.168.1.20") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    keyboardActions = KeyboardActions(onDone = { viewModel.onConnectClick(hostText.value) }),
                    modifier = Modifier.fillMaxWidth().width(420.dp),
                    singleLine = true
                )

                Spacer(modifier = Modifier.height(12.dp))

                // Connect button
                Button(
                    onClick = { viewModel.onConnectClick(hostText.value) },
                    modifier = Modifier.fillMaxWidth().width(420.dp).height(48.dp),
                    enabled = hostText.value.isNotBlank(),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.primary
                    )
                ) {
                    Text("Подключиться", fontWeight = FontWeight.SemiBold)
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Find button
                OutlinedButton(
                    onClick = { viewModel.onFindClick() },
                    modifier = Modifier.fillMaxWidth().width(420.dp).height(48.dp)
                ) {
                    Text("Найти PS4 в сети")
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Test button
                OutlinedButton(
                    onClick = { viewModel.onTestClick(hostText.value) },
                    modifier = Modifier.fillMaxWidth().width(420.dp).height(48.dp)
                ) {
                    Text("Проверить соединение 🔍")
                }

                Spacer(modifier = Modifier.height(16.dp))

                // Status
                when (currentUiState) {
                    is ConnectUiState.Connecting -> {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.Center
                        ) {
                            CircularProgressIndicator()
                            Spacer(modifier = Modifier.width(12.dp))
                            Text("Подключаюсь к ${currentUiState.host}…")
                        }
                    }
                    is ConnectUiState.Testing -> {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.Center
                        ) {
                            CircularProgressIndicator()
                            Spacer(modifier = Modifier.width(12.dp))
                            Text("Проверяю соединение…")
                        }
                    }
                    is ConnectUiState.Scanning -> {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.Center
                        ) {
                            CircularProgressIndicator()
                            Spacer(modifier = Modifier.width(12.dp))
                            Text("Ищу PS4…")
                        }
                    }
                    is ConnectUiState.Error -> {
                        Text(
                            text = currentUiState.message,
                            color = MaterialTheme.colorScheme.error,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    is ConnectUiState.Success -> {
                        // Navigation handled by observer
                    }
                    is ConnectUiState.QrScanned -> {
                        // Handled
                    }
                    else -> {}
                }
            }
        }
    }
}