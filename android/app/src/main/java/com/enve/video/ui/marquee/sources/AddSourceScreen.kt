package com.enve.video.ui.marquee.sources

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.core.model.ConnectionType
import com.enve.video.providers.silo.SiloProfile
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChip
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.settings.brandLogoRes
import com.enve.video.ui.sources.AddSourceViewModel

private enum class JfMethod { Password, QuickConnect }
private enum class EmbyMethod { Password, ApiKey, Connect }

private enum class SiloMethod { Password, SingleSignOn }

private enum class WebDavPreset(
    val connectionType: ConnectionType,
    val fixedUrl: String?,
    val suggestedName: String?,
    val usernameLabel: String,
    val helperText: String,
) {
    Generic(
        connectionType = ConnectionType.WEBDAV,
        fixedUrl = null,
        suggestedName = null,
        usernameLabel = "Username",
        helperText = "Connect to any WebDAV-compatible server using a URL and credentials.",
    ),
    TorBox(
        connectionType = ConnectionType.TORBOX,
        fixedUrl = "https://webdav.torbox.app",
        suggestedName = "TorBox",
        usernameLabel = "Email",
        helperText = "Uses TorBox's hosted WebDAV endpoint over HTTPS.",
    ),
    Premiumize(
        connectionType = ConnectionType.PREMIUMIZE,
        fixedUrl = "https://www.premiumize.me",
        suggestedName = "Premiumize",
        usernameLabel = "",
        helperText = "Uses your Premiumize API key to browse your cloud files.",
    );

    companion object {
        fun forType(type: ConnectionType) = entries.firstOrNull { it.connectionType == type } ?: Generic
    }
}

@Composable
fun AddSourceScreen(
    navController: NavController,
    prefilledType: ConnectionType? = null,
    viewModel: AddSourceViewModel = hiltViewModel(),
) {
    AddSourceForm(
        type = prefilledType ?: ConnectionType.JELLYFIN,
        viewModel = viewModel,
        onDismiss = { navController.popBackStack() },
    )
}

// Reusable connect form — used both as a pushed Settings screen and inside the
// sign-in "Add a different source" sheet.
@Composable
fun AddSourceForm(
    type: ConnectionType,
    viewModel: AddSourceViewModel,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current

    var https by remember { mutableStateOf(true) }
    var serverUrl by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var method by remember { mutableStateOf(JfMethod.Password) }
    var embyMethod by remember { mutableStateOf(EmbyMethod.Password) }
    var siloMethod by remember { mutableStateOf(SiloMethod.Password) }
    val siloSso = type == ConnectionType.SILO && siloMethod == SiloMethod.SingleSignOn
    val context = LocalContext.current
    val isWebDavFlow = type == ConnectionType.WEBDAV || type == ConnectionType.TORBOX || type == ConnectionType.PREMIUMIZE
    var webDavPreset by remember(type) { mutableStateOf(WebDavPreset.forType(type)) }
    val selectedType = if (isWebDavFlow) webDavPreset.connectionType else type

    LaunchedEffect(webDavPreset) {
        if (isWebDavFlow) {
            serverUrl = ""
            name = webDavPreset.suggestedName.orEmpty()
            username = ""
            password = ""
        }
    }

    LaunchedEffect(state.done) { if (state.done) onDismiss() }
    LaunchedEffect(state.browserUrl) {
        val url = state.browserUrl ?: return@LaunchedEffect
        viewModel.browserLaunched()
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        } catch (_: ActivityNotFoundException) {
            viewModel.cancelPending()
        }
    }
    // The sign-in sheet shares one ViewModel across forms, so leaving a form must
    // abandon its attempt rather than wait for onCleared.
    DisposableEffect(Unit) {
        onDispose { viewModel.cancelPending() }
    }

    fun resolvedUrl(): String {
        webDavPreset.fixedUrl?.let { return it }
        val t = serverUrl.trim().trimEnd('/')
        if (t.isEmpty()) return ""
        return if (t.startsWith("http", true)) t else (if (https) "https://" else "http://") + t
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                GlyphButton(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Back", onClick = onDismiss)
                Text(type.displayName, style = MarqueeType.screenTitle, color = m.text)
            }

            Column(
                Modifier
                    .weight(1f)
                    .verticalScroll(rememberScrollState())
                    .imePadding()
                    .navigationBarsPadding()
                    .padding(horizontal = 24.dp)
                    .padding(bottom = bottomInset + 24.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                // Branded header
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    val logo = type.brandLogoRes
                    if (logo != null) {
                        Image(painterResource(logo), null, Modifier.size(72.dp), contentScale = ContentScale.Fit)
                        Spacer(Modifier.height(10.dp))
                    }
                    Text(if (isWebDavFlow) "WebDAV" else type.displayName, style = MarqueeType.display(22.sp, FontWeight.SemiBold), color = m.text)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        when (type) {
                            ConnectionType.SILO -> "Connect directly to the native Silo API."
                            ConnectionType.TORBOX, ConnectionType.PREMIUMIZE, ConnectionType.WEBDAV -> webDavPreset.helperText
                            else -> "Connect to your ${type.displayName} media server."
                        },
                        style = MarqueeType.ui(14.sp),
                        color = m.textSecondary,
                        textAlign = TextAlign.Center,
                    )
                }

                val embyConnect = type == ConnectionType.EMBY && embyMethod == EmbyMethod.Connect
                val picking = state.userChoices.isNotEmpty() || state.serverChoices.isNotEmpty() ||
                    state.siloProfileChoices.isNotEmpty() || state.siloSignInProviders.isNotEmpty()
                if (isWebDavFlow && !picking) {
                    ConnectCard("Service") {
                        WebDavPresetPicker(webDavPreset) { webDavPreset = it }
                        Spacer(Modifier.height(8.dp))
                        Text(webDavPreset.helperText, style = MarqueeType.ui(12.sp), color = m.textSecondary)
                    }
                }
                if (!embyConnect && !picking) {
                    ConnectCard("Server") {
                        if (webDavPreset.fixedUrl == null) {
                            Overline("Connection Scheme")
                            Spacer(Modifier.height(8.dp))
                            ChipToggle(listOf("HTTPS", "HTTP"), if (https) 0 else 1) { https = it == 0 }
                            Spacer(Modifier.height(12.dp))
                        }
                        ConnectField(
                            "Server URL", webDavPreset.fixedUrl ?: serverUrl, { serverUrl = it }, Icons.Filled.Public,
                            keyboard = KeyboardType.Uri,
                            placeholder = if (isWebDavFlow) "192.168.1.100" else if (type == ConnectionType.SILO) "192.168.1.100:8080" else "192.168.1.100:8096",
                            enabled = webDavPreset.fixedUrl == null,
                        )
                        if (type == ConnectionType.EMBY) {
                            Spacer(Modifier.height(12.dp))
                            DiscoveryButton(busy = state.isDiscovering) { viewModel.discoverEmbyServers() }
                            state.discoveredEmbyServers.forEach { server ->
                                Spacer(Modifier.height(8.dp))
                                DiscoveredServerRow(server.name, server.address) { serverUrl = server.address }
                            }
                        }
                        if (isWebDavFlow) {
                            Spacer(Modifier.height(12.dp))
                            ConnectField("Display name (optional)", name, { name = it }, Icons.Filled.Public)
                        }
                    }
                }

                if (type == ConnectionType.JELLYFIN) {
                    ConnectCard("Sign-In Method") {
                        ChipToggle(listOf("Password", "Quick Connect"), if (method == JfMethod.Password) 0 else 1) {
                            method = if (it == 0) JfMethod.Password else JfMethod.QuickConnect
                        }
                    }
                }
                if (type == ConnectionType.SILO && !picking) {
                    ConnectCard("Sign-In Method") {
                        ChipToggle(listOf("Password", "Single Sign-On"), siloMethod.ordinal) { siloMethod = SiloMethod.entries[it] }
                    }
                }
                if (type == ConnectionType.EMBY && !picking) {
                    ConnectCard("Sign-In Method") {
                        val idx = when (embyMethod) { EmbyMethod.Password -> 0; EmbyMethod.ApiKey -> 1; EmbyMethod.Connect -> 2 }
                        ChipToggle(listOf("Password", "API Key", "Connect"), idx) { embyMethod = EmbyMethod.entries[it] }
                    }
                }

                if (state.userChoices.isNotEmpty()) {
                    PickerCard("Choose a User", state.userChoices) { viewModel.selectEmbyUser(it) }
                }
                if (state.serverChoices.isNotEmpty()) {
                    PickerCard("Choose a Server", state.serverChoices) { viewModel.selectConnectServer(it) }
                }
                if (state.siloSignInProviders.isNotEmpty()) {
                    PickerCard("Choose a Sign-In Provider", state.siloSignInProviders.map { it.id to it.displayName }) {
                        viewModel.selectSiloSignInProvider(it)
                    }
                }
                if (state.siloProfileChoices.isNotEmpty()) {
                    SiloProfilePickerCard(
                        profiles = state.siloProfileChoices,
                        isBusy = state.isSubmitting,
                    ) { profile, pin -> viewModel.selectSiloProfile(profile, pin) }
                }

                if (picking) {
                    // Picker shown above; no credential fields.
                } else if (type == ConnectionType.JELLYFIN && method == JfMethod.QuickConnect) {
                    ConnectCard("Quick Connect") {
                        val code = state.quickConnectCode
                        if (code != null) {
                            Text(
                                code,
                                style = MarqueeType.ui(34.sp, FontWeight.Bold).copy(fontFamily = FontFamily.Monospace),
                                color = m.ember, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center,
                            )
                        } else {
                            Text("Tap below to get a code, then enter it on a device already signed in to Jellyfin.", style = MarqueeType.ui(14.sp), color = m.textSecondary)
                        }
                    }
                } else if (selectedType == ConnectionType.PREMIUMIZE || (type == ConnectionType.EMBY && embyMethod == EmbyMethod.ApiKey)) {
                    ConnectCard("Credentials") {
                        ConnectField("API Key", password, { password = it }, Icons.Filled.Lock, secure = true)
                        if (type == ConnectionType.EMBY) {
                            Spacer(Modifier.height(8.dp))
                            Text("Create one in Emby → Dashboard → Advanced → API Keys.", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                        }
                    }
                } else if (siloSso) {
                    ConnectCard("Single Sign-On") {
                        Text("Signs in through your server's identity provider in the browser, then returns here.", style = MarqueeType.ui(14.sp), color = m.textSecondary)
                    }
                } else if (embyConnect) {
                    ConnectCard("Emby Connect") {
                        ConnectField("Username or email", username, { username = it }, Icons.Filled.Person)
                        Spacer(Modifier.height(12.dp))
                        ConnectField("Password", password, { password = it }, Icons.Filled.Lock, secure = true)
                        Spacer(Modifier.height(8.dp))
                        Text("Signs in with your emby.media account and finds servers the admin has linked to you.", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                    }
                } else {
                    ConnectCard("Credentials") {
                        ConnectField(if (isWebDavFlow) webDavPreset.usernameLabel else "Username", username, { username = it }, Icons.Filled.Person)
                        Spacer(Modifier.height(12.dp))
                        ConnectField("Password", password, { password = it }, Icons.Filled.Lock, secure = true)
                    }
                }

                state.statusText?.let { StatusBanner(it) }
                state.errorText?.let { ErrorBanner(it) }

                if (!picking) {
                    val isQc = type == ConnectionType.JELLYFIN && method == JfMethod.QuickConnect
                    val title = when {
                        isQc && state.quickConnectCode == null -> "Get Quick Connect Code"
                        siloSso -> "Continue in Browser"
                        else -> "Connect"
                    }
                    ConnectButton(title, state.isSubmitting) {
                        when {
                            selectedType == ConnectionType.TORBOX -> viewModel.connectTorBox(name, username, password)
                            selectedType == ConnectionType.PREMIUMIZE -> viewModel.connectPremiumize(name, password)
                            type == ConnectionType.EMBY && embyMethod == EmbyMethod.ApiKey -> viewModel.connectEmbyApiKey(resolvedUrl(), password)
                            type == ConnectionType.EMBY && embyMethod == EmbyMethod.Connect -> viewModel.connectEmbyConnect(username, password)
                            selectedType == ConnectionType.WEBDAV -> viewModel.connectWebDav(name, resolvedUrl(), username, password)
                            isQc -> if (state.quickConnectCode == null) viewModel.startQuickConnect(resolvedUrl())
                            siloSso -> viewModel.startSiloSignIn(resolvedUrl())
                            else -> viewModel.connect(type, name, resolvedUrl(), username, password)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PickerCard(header: String, choices: List<Pair<String, String>>, onSelect: (String) -> Unit) {
    val m = MarqueeTheme.palette
    ConnectCard(header) {
        choices.forEachIndexed { i, (id, label) ->
            if (i > 0) Spacer(Modifier.height(6.dp))
            val interaction = remember { MutableInteractionSource() }
            Text(
                label,
                style = MarqueeType.ui(16.sp, FontWeight.Medium),
                color = m.text,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(m.bgSunken)
                    .clickable(interaction, indication = null) { onSelect(id) }.padding(14.dp),
            )
        }
    }
}

// Silo profile choice: tapping a PIN-less profile binds it immediately; a
// PIN-locked one reveals the PIN field and an Unlock button.
@Composable
private fun SiloProfilePickerCard(
    profiles: List<SiloProfile>,
    isBusy: Boolean,
    onSelect: (SiloProfile, String?) -> Unit,
) {
    val m = MarqueeTheme.palette
    var selected by remember { mutableStateOf<SiloProfile?>(null) }
    var pin by remember { mutableStateOf("") }
    ConnectCard("Choose a Profile") {
        profiles.forEachIndexed { i, profile ->
            if (i > 0) Spacer(Modifier.height(6.dp))
            val interaction = remember { MutableInteractionSource() }
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
                    .background(if (selected == profile) m.emberSoft else m.bgSunken)
                    .clickable(interaction, indication = null, enabled = !isBusy) {
                        pin = ""
                        selected = profile
                        if (!profile.hasPIN) onSelect(profile, null)
                    }
                    .padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Icon(
                    if (profile.hasPIN) Icons.Filled.Lock else Icons.Filled.Person,
                    contentDescription = null,
                    tint = if (selected == profile) m.ember else m.textSecondary,
                    modifier = Modifier.size(20.dp),
                )
                Text(profile.name, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text, modifier = Modifier.weight(1f))
                if (profile.isPrimary) {
                    Text("Primary", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                }
            }
        }
        if (selected?.hasPIN == true) {
            Spacer(Modifier.height(12.dp))
            ConnectField("Profile PIN", pin, { pin = it }, Icons.Filled.Lock, secure = true, keyboard = KeyboardType.NumberPassword)
            Spacer(Modifier.height(12.dp))
            ConnectButton("Unlock", isBusy) {
                selected?.let { if (pin.isNotEmpty()) onSelect(it, pin) }
            }
        }
    }
}

@Composable
private fun ConnectCard(header: String, content: @Composable () -> Unit) {
    val m = MarqueeTheme.palette
    Column {
        Overline(header, Modifier.padding(start = 4.dp, bottom = 8.dp))
        MarqueeChrome(
            shape = MarqueeChromeShape.Rounded(Marquee.radiusCard),
            fill = m.bgElevated,
            stroke = m.hairline,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Column(Modifier.fillMaxWidth().padding(16.dp)) { content() }
        }
    }
}

@Composable
private fun ChipToggle(options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        options.forEachIndexed { i, label ->
            MarqueeChip(title = label, isSelected = i == selected) { onSelect(i) }
        }
    }
}

@Composable
private fun WebDavPresetPicker(selected: WebDavPreset, onSelect: (WebDavPreset) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        OutlinedTextField(
            value = selected.name,
            onValueChange = {},
            readOnly = true,
            label = { Text("Provider") },
            modifier = Modifier.fillMaxWidth(),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = MarqueeTheme.palette.ember,
                focusedLabelColor = MarqueeTheme.palette.ember,
            ),
        )
        Box(Modifier.fillMaxWidth().height(56.dp).clickable { expanded = true })
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            WebDavPreset.entries.forEach { preset ->
                DropdownMenuItem(
                    text = { Text(preset.name) },
                    onClick = {
                        expanded = false
                        onSelect(preset)
                    },
                )
            }
        }
    }
}

@Composable
private fun ConnectField(
    label: String, value: String, onChange: (String) -> Unit, icon: ImageVector,
    secure: Boolean = false, keyboard: KeyboardType = KeyboardType.Text, placeholder: String? = null, enabled: Boolean = true,
) {
    val m = MarqueeTheme.palette
    OutlinedTextField(
        value = value, onValueChange = onChange, label = { Text(label) }, enabled = enabled,
        leadingIcon = { Icon(icon, contentDescription = null) },
        singleLine = true,
        placeholder = placeholder?.let { { Text(it) } },
        visualTransformation = if (secure) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard),
        modifier = Modifier.fillMaxWidth(),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = m.ember,
            cursorColor = m.ember,
            focusedLabelColor = m.ember,
            focusedLeadingIconColor = m.ember,
        ),
    )
}

@Composable
private fun ConnectButton(title: String, busy: Boolean, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth().pressable(interaction).defaultMinSize(minHeight = 52.dp)
            .clip(RoundedCornerShape(50)).background(m.ember)
            .clickable(interaction, indication = null, enabled = !busy) { onClick() }
            .padding(vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (busy) {
            CircularProgressIndicator(color = m.readableOnEmber, modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
        } else {
            Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = null, tint = m.readableOnEmber, modifier = Modifier.size(19.dp))
        }
        Text(if (busy) "Connecting…" else title, style = MarqueeType.ui(16.sp, FontWeight.SemiBold), color = m.readableOnEmber)
    }
}

@Composable
private fun DiscoveryButton(busy: Boolean, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth().pressable(interaction).clip(RoundedCornerShape(12.dp)).background(m.bgSunken)
            .clickable(interaction, indication = null, enabled = !busy) { onClick() }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (busy) {
            CircularProgressIndicator(color = m.ember, modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
            Spacer(Modifier.width(8.dp))
        }
        Text(if (busy) "Searching…" else "Find Emby Servers", style = MarqueeType.ui(15.sp, FontWeight.Medium), color = m.text)
    }
}

@Composable
private fun DiscoveredServerRow(name: String, address: String, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Column(
        Modifier.fillMaxWidth().pressable(interaction).clip(RoundedCornerShape(10.dp)).background(m.bgSunken)
            .clickable(interaction, indication = null) { onClick() }
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(name, style = MarqueeType.ui(15.sp, FontWeight.Medium), color = m.text)
        Text(address, style = MarqueeType.ui(12.sp), color = m.textSecondary, maxLines = 1)
    }
}

@Composable
private fun StatusBanner(message: String) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color3B82F6.copy(alpha = 0.12f)).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CircularProgressIndicator(color = Color3B82F6, modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
        Spacer(Modifier.width(12.dp))
        Text(message, style = MarqueeType.ui(14.sp), color = m.text)
    }
}

@Composable
private fun ErrorBanner(message: String) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(m.statusWarn.copy(alpha = 0.14f)).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.Warning, contentDescription = null, tint = m.statusWarn, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(message, style = MarqueeType.ui(14.sp), color = m.text)
    }
}

private val Color3B82F6 = androidx.compose.ui.graphics.Color(0xFF3B82F6)
