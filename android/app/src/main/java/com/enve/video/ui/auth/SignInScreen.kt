package com.enve.video.ui.auth

import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import com.enve.video.R
import com.enve.video.core.model.ConnectionType
import com.enve.video.ui.marquee.EmberButton
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.ScreenGlow
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.marquee.settings.SourceTileGrid
import com.enve.video.ui.marquee.sources.AddSourceForm
import com.enve.video.ui.sources.AddSourceViewModel

// Sign-in landing: the Video Collection art under a warm cream glow, one lit action.
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SignInScreen(
    onSignInWithPlex: () -> Unit,
    addSourceViewModel: AddSourceViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val context = LocalContext.current
    var showOtherSources by remember { mutableStateOf(false) }
    var formType by remember { mutableStateOf<ConnectionType?>(null) }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    val treePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val label = uri.lastPathSegment?.substringAfterLast(':')?.substringAfterLast('/') ?: "Local Storage"
            addSourceViewModel.connectLocal(uri.toString(), label)
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(m.bg)) {
        val availableHeight = maxHeight
        Column(
            Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .heightIn(min = availableHeight)
                .statusBarsPadding()
                .padding(horizontal = 32.dp)
                .navigationBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {

            Box(contentAlignment = Alignment.Center) {
                ScreenGlow(
                    tint = m.cream,
                    breathe = false,
                    intensity = 0.6f,
                    modifier = Modifier.size(220.dp),
                )
                Image(
                    painterResource(R.drawable.enve_video_logo),
                    contentDescription = null,
                    modifier = Modifier.size(144.dp),
                )
            }

            Spacer(Modifier.height(14.dp))
            Column(
                Modifier.semantics(mergeDescendants = true) { heading() },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Overline("Your Enve Collection")
                Text(
                    "Enve Video Player",
                    style = MarqueeType.display(34.sp),
                    color = m.text,
                    textAlign = TextAlign.Center,
                )
            }
            Spacer(Modifier.height(8.dp))
            Text(
                "Movies and shows from Plex, Silo, Jellyfin, Emby, WebDAV, and local files, gathered on one shelf.",
                style = MarqueeType.ui(14.sp),
                color = m.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 420.dp),
            )

            Spacer(Modifier.height(32.dp))

            EmberButton(
                title = "Sign in with Plex",
                icon = Icons.Outlined.AccountCircle,
                modifier = Modifier.widthIn(max = 480.dp).fillMaxWidth(),
                onClick = onSignInWithPlex,
            )
            Spacer(Modifier.height(14.dp))
            val interaction = remember { MutableInteractionSource() }
            Text(
                "Add a different source",
                style = MarqueeType.ui(14.sp, FontWeight.Medium),
                color = m.ember,
                modifier = Modifier
                    .pressable(interaction)
                    .clickable(interaction, indication = null, role = Role.Button) { showOtherSources = true }
                    .defaultMinSize(minHeight = 48.dp)
                    .wrapContentHeight()
                    .padding(horizontal = 12.dp),
            )
            Spacer(Modifier.height(32.dp))
        }
    }

    if (showOtherSources) {
        ModalBottomSheet(
            onDismissRequest = { showOtherSources = false; formType = null },
            sheetState = sheetState,
            containerColor = m.bgElevated,
        ) {
            val type = formType
            if (type == null) {
                Text(
                    "Add a Source",
                    style = MarqueeType.display(22.sp, FontWeight.SemiBold),
                    color = m.text,
                    modifier = Modifier.padding(start = 20.dp, bottom = 8.dp),
                )
                SourceTileGrid(onSelect = { selected ->
                    when (selected) {
                        ConnectionType.LOCAL -> { showOtherSources = false; treePicker.launch(null) }
                        ConnectionType.PLEX -> { showOtherSources = false; onSignInWithPlex() }
                        else -> formType = selected
                    }
                })
                Spacer(Modifier.height(24.dp))
            } else {
                Box(Modifier.fillMaxWidth().fillMaxHeight(0.92f)) {
                    AddSourceForm(
                        type = type,
                        viewModel = addSourceViewModel,
                        onDismiss = { formType = null },
                    )
                }
            }
        }
    }
}
