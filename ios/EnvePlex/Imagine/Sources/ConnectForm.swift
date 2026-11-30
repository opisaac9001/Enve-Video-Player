import SwiftUI

// MARK: - Shared server card

struct MarqueeConnectServerCard: View {
    @Binding var scheme: ConnectURLScheme
    @Binding var serverURL: String
    var placeholder: String = "192.168.1.100:8096"

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Server").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Connection Scheme")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                        Picker("Scheme", selection: $scheme) {
                            ForEach(ConnectURLScheme.allCases) { s in
                                Text(s.displayName).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    MarqueeConnectField(label: "Server URL", text: $serverURL,
                                        keyboard: .URL, icon: "globe",
                                        placeholder: placeholder)
                }
            }
        }
    }
}

// MARK: - Connect button

struct MarqueeConnectButton: View {
    let title: String
    var busyTitle: String = "Connecting..."
    let isBusy: Bool
    let isDisabled: Bool
    var systemImage: String = "arrow.right.circle.fill"
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().scaleEffect(0.9).tint(marquee.readableOnEmber)
                } else {
                    Image(systemName: systemImage)
                }
                Text(isBusy ? busyTitle : title)
                    .font(.marqueeUI(16, weight: .semibold))
            }
            .foregroundStyle(marquee.readableOnEmber)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background {
                MarqueeChrome(shape: .capsule, fill: marquee.ember, tint: marquee.ember)
            }
            .opacity(isDisabled && !isBusy ? 0.45 : 1)
        }
        .buttonStyle(PressableStyle())
        .disabled(isDisabled || isBusy)
    }
}

// MARK: - Status banner

struct MarqueeConnectStatusBanner: View {
    let message: String

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(spacing: 12) {
            ProgressView().scaleEffect(0.8).tint(marquee.ember)
            Text(message)
                .font(.marqueeUI(14))
                .foregroundStyle(marquee.text)
            Spacer()
        }
        .padding(14)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.emberSoft,
                tint: marquee.ember,
                interactive: false
            )
        }
    }
}

// MARK: - Error banner

struct MarqueeConnectErrorBanner: View {
    let message: String

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(marquee.statusWarn)
                .font(.marqueeUI(18))
            Text(message)
                .font(.marqueeUI(14))
                .foregroundStyle(marquee.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(14)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.statusWarn.opacity(0.12),
                stroke: marquee.statusWarn.opacity(0.3),
                tint: marquee.statusWarn,
                interactive: false
            )
        }
    }
}

// MARK: - Themed text field

struct MarqueeConnectField: View {
    let label: String
    @Binding var text: String
    var isSecure: Bool = false
    var keyboard: UIKeyboardType = .default
    var icon: String? = nil
    var placeholder: String? = nil
    var isEnabled: Bool = true

    @Environment(\.marquee) private var marquee

    @State private var showingSecure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.marqueeUI(12))
                .foregroundStyle(marquee.textSecondary)

            HStack {
                if let icon {
                    Image(systemName: icon)
                        .foregroundStyle(marquee.textTertiary)
                        .frame(width: 24)
                }

                if isSecure && !showingSecure {
                    SecureField("", text: $text,
                                prompt: Text(placeholder ?? label).foregroundColor(marquee.textTertiary))
                        .foregroundStyle(isEnabled ? marquee.text : marquee.textSecondary)
                        .autocorrectionDisabled()
                        .disabled(!isEnabled)
                } else {
                    TextField("", text: $text,
                              prompt: Text(placeholder ?? label).foregroundColor(marquee.textTertiary))
                        .foregroundStyle(isEnabled ? marquee.text : marquee.textSecondary)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(!isEnabled)
                }

                if isSecure {
                    Button {
                        showingSecure.toggle()
                    } label: {
                        Image(systemName: showingSecure ? "eye.slash.fill" : "eye.fill")
                            .foregroundStyle(marquee.textTertiary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(14)
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusInner),
                    fill: marquee.bgSunken.opacity(marquee.isInk ? 0.6 : 1),
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated,
                    interactive: false
                )
            }
            .opacity(isEnabled ? 1 : 0.6)
        }
    }
}

// MARK: - WebDAV preset card

struct MarqueeWebDAVPresetCard: View {
    @Binding var preset: WebDAVPreset

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Service").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Provider", selection: $preset) {
                        ForEach(WebDAVPreset.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(marquee.ember)
                    Text(preset.helperText)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - WebDAV server card (URL read-only for fixed presets)

struct MarqueeWebDAVServerCard: View {
    @Binding var scheme: ConnectURLScheme
    @Binding var serverURL: String
    @Binding var connectionName: String
    let placeholder: String
    var isURLEditable: Bool = true

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Server").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 16) {
                    if isURLEditable {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Connection Scheme")
                                .font(.marqueeUI(12))
                                .foregroundStyle(marquee.textSecondary)
                            Picker("Scheme", selection: $scheme) {
                                ForEach(ConnectURLScheme.allCases) { s in
                                    Text(s.displayName).tag(s)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    MarqueeConnectField(
                        label: "Server URL",
                        text: $serverURL,
                        keyboard: .URL,
                        icon: "globe",
                        placeholder: placeholder,
                        isEnabled: isURLEditable
                    )
                    MarqueeConnectField(
                        label: "Connection Name (Optional)",
                        text: $connectionName,
                        icon: "tag",
                        placeholder: "My Server"
                    )
                }
            }
        }
    }
}

// MARK: - Auth method picker

struct MarqueeAuthMethodPicker: View {
    @Binding var method: WebDAVAuthMethod

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Sign-In Method").padding(.leading, 4)
            MarqueeSettingsCard {
                Picker("Method", selection: $method) {
                    ForEach(WebDAVAuthMethod.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }
}

// MARK: - Quick Connect code display card

struct MarqueeQuickConnectCard: View {
    let code: String?
    let isPolling: Bool

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Quick Connect").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 16) {
                    if let code {
                        Text("Enter this code on a device already signed in to your server:")
                            .font(.marqueeUI(14))
                            .foregroundStyle(marquee.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)

                        Text(code)
                            .font(.system(size: Marquee.scaled(44), weight: .bold, design: .monospaced))
                            .foregroundStyle(marquee.ember)
                            .tracking(8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)

                        if isPolling {
                            HStack(spacing: 8) {
                                ProgressView().scaleEffect(0.8).tint(marquee.ember)
                                Text("Waiting for approval…")
                                    .font(.marqueeUI(12))
                                    .foregroundStyle(marquee.textSecondary)
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.8).tint(marquee.ember)
                            Text("Generating code…")
                                .font(.marqueeUI(14))
                                .foregroundStyle(marquee.textSecondary)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

// MARK: - Connect flow header (logo + name + tagline)

struct MarqueeConnectHeader: View {
    var asset: String?
    var glyph: String?
    let title: String
    let tagline: String

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(spacing: 16) {
            if let asset {
                Image(asset)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 72, height: 72)
            } else if let glyph {
                Image(systemName: glyph)
                    .font(.system(size: Marquee.scaled(52)))
                    .foregroundStyle(marquee.ember)
            }
            VStack(spacing: 6) {
                Text(title)
                    .font(.marqueeDisplay(24))
                    .foregroundStyle(marquee.text)
                Text(tagline)
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}
