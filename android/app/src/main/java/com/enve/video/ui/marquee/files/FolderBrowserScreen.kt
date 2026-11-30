package com.enve.video.ui.marquee.files

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.FolderOff
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.core.providers.FileNode
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.files.FilesViewModel
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.pressable
import kotlinx.coroutines.launch

// Browses one file source. Folder navigation is an in-screen stack so deep
// trees don't need a route per level; system back pops to the parent folder.
@Composable
fun FolderBrowserScreen(
    navController: NavController,
    connectionId: String,
    viewModel: FilesViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val bottomInset = LocalBottomBarInset.current
    val scope = rememberCoroutineScope()

    val sources by viewModel.connections.collectAsStateWithLifecycle()
    val rootName = sources.firstOrNull { it.id == connectionId }?.name ?: "Files"

    var stack by remember { mutableStateOf(listOf<FileNode>()) } // empty = root
    var nodes by remember { mutableStateOf<List<FileNode>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }

    suspend fun loadCurrent() {
        loading = true
        nodes = when (val current = stack.lastOrNull()) {
            null -> viewModel.listRoot(connectionId)
            else -> viewModel.listFolder(connectionId, current)
        }
        loading = false
    }

    LaunchedEffect(stack) { loadCurrent() }

    BackHandler(enabled = stack.isNotEmpty()) { stack = stack.dropLast(1) }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                GlyphButton(
                    Icons.AutoMirrored.Outlined.ArrowBack,
                    contentDescription = "Back",
                    onClick = { if (stack.isEmpty()) navController.popBackStack() else stack = stack.dropLast(1) },
                )
                Text(
                    stack.lastOrNull()?.name ?: rootName,
                    style = MarqueeType.screenTitle,
                    color = m.text,
                    maxLines = 1,
                )
            }

            when {
                loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = m.ember)
                }
                nodes.isEmpty() -> MarqueeEmpty(
                    glyph = Icons.Outlined.FolderOff,
                    title = "Empty folder",
                    line = "Nothing to play here.",
                )
                else -> LazyColumn(
                    contentPadding = PaddingValues(start = 24.dp, end = 24.dp, top = 4.dp, bottom = bottomInset + 16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(nodes.size, key = { nodes[it].id }) { index ->
                        val node = nodes[index]
                        FileRow(node) {
                            if (node.isFolder) {
                                stack = stack + node
                            } else {
                                scope.launch {
                                    val url = viewModel.resolvePlayable(connectionId, node) ?: return@launch
                                    // base64 so content:// %3A/%2F escapes survive the nav route.
                                    val enc = android.util.Base64.encodeToString(
                                        url.toByteArray(), android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP,
                                    )
                                    navController.navigate("fileplayer/$enc")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun FileRow(node: FileNode, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    MarqueeChrome(
        shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
        fill = m.bgElevated,
        stroke = m.hairline,
        modifier = Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clickable(interaction, indication = null, onClick = onClick),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Icon(
                if (node.isFolder) Icons.Outlined.Folder else Icons.Outlined.PlayCircle,
                contentDescription = null,
                tint = if (node.isFolder) m.ember else m.textSecondary,
                modifier = Modifier.size(22.dp),
            )
            Text(
                node.name,
                style = MarqueeType.ui(16.sp, FontWeight.Medium),
                color = m.text,
                maxLines = 1,
                modifier = Modifier.weight(1f),
            )
            if (node.isFolder) {
                Icon(
                    Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                    contentDescription = null,
                    tint = m.textTertiary,
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}
