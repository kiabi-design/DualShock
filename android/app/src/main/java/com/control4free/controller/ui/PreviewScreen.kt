package com.control4free.controller.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.control4free.controller.AppController
import com.control4free.controller.ControllerView
import com.control4free.controller.LayoutStore
import com.control4free.controller.tr

/**
 * Preview screen: shows the on-screen controller, lets you press buttons for visual feedback,
 * but doesn't connect to PS4. Great for testing layout.
 */
@Composable
fun PreviewScreen(app: AppController) {
    Box(Modifier.fillMaxSize().background(Theme.background)) {
        val holder = remember { arrayOfNulls<ControllerView>(1) }
        DisposableEffect(Unit) {
            val listener: () -> Unit = { holder[0]?.reloadLayout() }
            LayoutStore.listeners.add(listener)
            onDispose { LayoutStore.listeners.remove(listener) }
        }
        // Controller view (added first so it's at the bottom)
        AndroidView(factory = { ctx -> ControllerView(ctx).also {
            holder[0] = it
            it.showLightbar(ControllerView.Light.ON, listOf(255, 25, 40)) // sample color, there is no PS4 here
        } }, modifier = Modifier.fillMaxSize())

        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            // Back button
            Box(
                Modifier.align(Alignment.TopStart).padding(start = 16.dp, top = 8.dp)
                    .clip(RoundedCornerShape(10.dp)).background(Color.Black.copy(alpha = 0.35f))
                    .clickable { app.showConnect(autoConnect = false) }
                    .padding(horizontal = 14.dp, vertical = 8.dp),
            ) {
                Text("← " + tr("Назад", "Back"), color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Medium)
            }

            Text(
                tr("Предпросмотр геймпада", "Gamepad Preview"),
                color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold,
                modifier = Modifier.align(Alignment.TopCenter).padding(top = 12.dp),
            )

            Text(
                tr("Нажимайте кнопки — это только предпросмотр, на PS4 данные не уходят",
                    "Press buttons — this is preview only, no data sent to PS4"),
                color = Color.White.copy(alpha = 0.6f), fontSize = 14.sp, textAlign = TextAlign.Center,
                modifier = Modifier.align(Alignment.BottomCenter).padding(start = 24.dp, end = 24.dp, bottom = 16.dp),
            )
        }
    }
}
