@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.control4free.presentation.keymapping

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.*
import androidx.compose.material3.ExperimentalMaterial3Api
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
import com.control4free.domain.model.Kind

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun KeyMappingScreen(
    viewModel: KeyMappingViewModel = koinViewModel(),
    onNavigateBack: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val currentUiState = uiState // Local copy for smart casting

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Клавиатура") },
                navigationIcon = { IconButton(onClick = onNavigateBack) { Icon(Icons.Filled.ArrowBack, contentDescription = "") } },
                actions = {
                    TextButton(onClick = { viewModel.onResetClick() }) { Text("Сброс") }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background)
            )
        },
        containerColor = MaterialTheme.colorScheme.background
    ) { padding ->
        when (currentUiState) {
            is KeyMappingUiState.Ready -> {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding)
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    // Assigned keys
                    Text("Назначенные клавиши", style = MaterialTheme.typography.titleMedium)
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(0.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        items(currentUiState.mappings) { item ->
                            MappingRow(
                                item = item,
                                onEdit = { viewModel.onEditClick(item.keyCode, item.kind) },
                                onDelete = { viewModel.onDeleteClick(item.keyCode) }
                            )
                        }
                    }

                    // Add button
                    Spacer(modifier = Modifier.height(16.dp))
                    OutlinedButton(
                        onClick = { viewModel.onAddClick() },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text("+ Добавить назначение")
                    }
                }
            }
            is KeyMappingUiState.Editing -> {
                KeyPickerDialog(
                    keyCode = currentUiState.keyCode,
                    currentKind = currentUiState.currentKind,
                    onConfirm = { kind -> viewModel.onKindSelected(currentUiState.keyCode, kind) },
                    onCancel = { viewModel.onDone() }
                )
            }
            is KeyMappingUiState.Adding -> {
                KeyPickerDialog(
                    keyCode = "",
                    currentKind = null,
                    onConfirm = { kind ->
                        // Would need to capture key press
                        viewModel.onDone()
                    },
                    onCancel = { viewModel.onDone() }
                )
            }
        }
    }
}

@Composable
fun MappingRow(
    item: MappingItem,
    onEdit: () -> Unit,
    onDelete: () -> Unit
) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(16.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(item.displayName, fontWeight = FontWeight.Medium)
            Text(item.kind.titleKey, color = MaterialTheme.colorScheme.primary)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = onEdit) { Text("Изменить") }
                TextButton(onClick = onDelete) { Text("Удалить") }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun KeyPickerDialog(
    keyCode: String,
    currentKind: com.control4free.domain.model.Kind?,
    onConfirm: (com.control4free.domain.model.Kind?) -> Unit,
    onCancel: () -> Unit
) {
    val kinds = com.control4free.domain.model.Kind.values()
        .filter { it != com.control4free.domain.model.Kind.LEFT_STICK && it != com.control4free.domain.model.Kind.RIGHT_STICK }
        .sortedBy { it.titleKey }

    // Custom dialog implementation using Box overlay (avoids Material3 Dialog API issues)
    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.Center
    ) {
        // Semi-transparent background
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.5f))
                .clickable { onCancel() }
        )

        // Dialog content
        Card(
            modifier = Modifier
                .padding(24.dp)
                .width(300.dp),
            elevation = CardDefaults.cardElevation(defaultElevation = 8.dp)
        ) {
            Column(
                modifier = Modifier.padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Text("Выберите действие", style = MaterialTheme.typography.titleMedium)
                Text(keyCode.ifBlank { "Нажмите клавишу…" }, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary)

                // Kind picker - simple list since we're already in a dialog
                var selectedKind by remember { mutableStateOf(currentKind) }
                Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    kinds.forEach { kind ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(16.dp)
                                .background(
                                    if (selectedKind == kind) MaterialTheme.colorScheme.primaryContainer
                                    else Color.Transparent,
                                    RoundedCornerShape(8.dp)
                                )
                                .clickable { selectedKind = kind }
                        ) {
                            Text(kind.titleKey, style = MaterialTheme.typography.bodyMedium)
                            if (selectedKind == kind) {
                                Spacer(modifier = Modifier.weight(1f))
                                Icon(
                                    imageVector = Icons.Filled.Check,
                                    contentDescription = "",
                                    tint = MaterialTheme.colorScheme.primary
                                )
                            }
                        }
                    }
                    // Unassigned option
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(16.dp)
                            .background(
                                if (selectedKind == null) MaterialTheme.colorScheme.primaryContainer
                                else Color.Transparent,
                                RoundedCornerShape(8.dp)
                            )
                            .clickable { selectedKind = null }
                    ) {
                        Text("— Не назначено —", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        if (selectedKind == null) {
                            Spacer(modifier = Modifier.weight(1f))
                            Icon(
                                imageVector = Icons.Filled.Check,
                                contentDescription = "",
                                tint = MaterialTheme.colorScheme.primary
                            )
                        }
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End
                ) {
                    TextButton(onClick = onCancel) { Text("Отмена") }
                    TextButton(onClick = { onConfirm(selectedKind) }) { Text("OK") }
                }
            }
        }
    }
}