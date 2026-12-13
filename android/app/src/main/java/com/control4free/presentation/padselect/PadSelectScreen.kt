package com.control4free.presentation.padselect

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.koin.androidx.compose.koinViewModel
import com.control4free.domain.model.ClientState

@Composable
fun PadSelectScreen(
    viewModel: PadSelectViewModel = koinViewModel(),
    onNavigateToController: () -> Unit,
    onNavigateToConnect: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val currentUiState = uiState // Local copy for smart casting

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
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = "Выберите контроллер",
                fontSize = 26.sp,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.onBackground
            )

            Spacer(modifier = Modifier.height(24.dp))

            when (currentUiState) {
                is PadSelectUiState.Loading -> {
                    CircularProgressIndicator(
                        modifier = Modifier.align(Alignment.CenterHorizontally)
                    )
                }
                is PadSelectUiState.Ready -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        currentUiState.pads.forEachIndexed { index, info ->
                            val enabled = !(info.clients == 1 && !info.mine)
                            val color = if (info.mine) MaterialTheme.colorScheme.primaryContainer
                            else if (enabled) MaterialTheme.colorScheme.surfaceContainerHighest
                            else MaterialTheme.colorScheme.surfaceContainer

                            Card(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(110.dp),
                                colors = CardDefaults.cardColors(containerColor = color),
                                onClick = if (enabled) { { viewModel.onPadClick(index) } } else { {} },
                                enabled = enabled
                            ) {
                                Column(
                                    modifier = Modifier.fillMaxSize().padding(16.dp),
                                    verticalArrangement = Arrangement.Center,
                                    horizontalAlignment = Alignment.CenterHorizontally
                                ) {
                                    Text(
                                        text = info.name,
                                        fontSize = 16.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        textAlign = TextAlign.Center
                                    )
                                    Spacer(modifier = Modifier.height(8.dp))
                                    Text(
                                        text = when (info.state) {
                                            "free" -> "Свободен"
                                            "connecting" -> "Создаётся…"
                                            "select" -> "Ждёт выбора пользователя"
                                            "ready" -> if (info.user.isBlank()) "Готов" else info.user
                                            "paused" -> "Пауза"
                                            "error" -> "Ошибка"
                                            else -> info.state
                                        },
                                        fontSize = 14.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        textAlign = TextAlign.Center
                                    )
                                }
                            }
                        }
                    }

                    if (currentUiState.isReconnecting) {
                        Spacer(modifier = Modifier.height(16.dp))
                        Text(
                            text = "Переподключение…",
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    currentUiState.message?.let { msg ->
                        Spacer(modifier = Modifier.height(16.dp))
                        Text(text = msg, color = MaterialTheme.colorScheme.error)
                    }
                }
                is PadSelectUiState.Claiming -> {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        CircularProgressIndicator()
                        Spacer(modifier = Modifier.height(16.dp))
                        Text("Создаю контроллер на PS4… это может занять до 20 секунд.")
                    }
                }
                is PadSelectUiState.Error -> {
                    Text(text = currentUiState.message, color = MaterialTheme.colorScheme.error)
                }
            }

            Spacer(modifier = Modifier.height(32.dp))

            OutlinedButton(
                onClick = onNavigateToConnect,
                modifier = Modifier.width(200.dp).height(44.dp)
            ) {
                Text("Отключиться")
            }
        }
    }
}