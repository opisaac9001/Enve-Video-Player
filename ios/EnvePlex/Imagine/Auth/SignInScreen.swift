import SwiftUI
import AuthenticationServices

struct SignInScreen: View {
    @State private var auth = AuthViewModel.shared
    @State private var showAddSource = false
    @Environment(\.marquee) private var marquee

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()

                VStack(spacing: 14) {
                    Image("EnveLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 144, height: 144)
                        .accessibilityHidden(true)
                        .background {
                            ScreenGlow(tint: marquee.cream, isBreathing: false, intensity: 0.6)
                                .frame(width: 420, height: 420)
                        }

                    VStack(spacing: 6) {
                        Overline("Your Enve Collection")
                        Text("Enve Video Player")
                            .font(.marqueeDisplay(34))
                            .foregroundStyle(marquee.text)
                            .multilineTextAlignment(.center)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)

                    Text("Movies and shows from Plex, Silo, Jellyfin, WebDAV, and local files, gathered on one shelf.")
                        .font(.marqueeUI(14))
                        .foregroundStyle(marquee.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .padding(.horizontal, 32)

                Spacer()

                VStack(spacing: 14) {
                    EmberButton(title: "Sign in with Plex", systemImage: "person.circle") {
                        Task { await auth.startSignIn() }
                    }

                    Button {
                        showAddSource = true
                    } label: {
                        Text("Add a different source")
                            .font(.marqueeUI(14, weight: .medium))
                            .foregroundStyle(marquee.ember)
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.horizontal, 32)

                Spacer().frame(height: 16)
            }
        }
        .sheet(isPresented: $showAddSource) {
            AddSourceScreen()
        }
    }
}

struct SignInProgressScreen: View {
    let pinCode: String
    let authURL: URL
    @State private var auth = AuthViewModel.shared
    @State private var webAuthSession: ASWebAuthenticationSession?
    @State private var sessionPresenter = WebAuthPresenter()
    @Environment(\.marquee) private var marquee

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()
            ScreenGlow(tint: marquee.ember, isBreathing: false, intensity: 0.4)
                .ignoresSafeArea()
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "checkmark.shield")
                    .font(.system(size: Marquee.scaled(48)))
                    .foregroundStyle(marquee.ember)

                Text("Sign in with Plex")
                    .font(.marqueeDisplay(24))
                    .foregroundStyle(marquee.text)

                Text("Sign in at plex.tv to continue.")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 8) {
                    ForEach(Array(pinCode.enumerated()), id: \.offset) { _, char in
                        Text(String(char))
                            .font(.system(size: Marquee.scaled(19), weight: .bold, design: .monospaced))
                            .frame(width: 40, height: 48)
                            .background {
                                MarqueeChrome(
                                    shape: .rounded(10),
                                    fill: marquee.bgElevated,
                                    stroke: marquee.hairline,
                                    tint: marquee.bgElevated,
                                    interactive: false
                                )
                            }
                            .foregroundStyle(marquee.text)
                    }
                }

                ProgressView()
                    .tint(marquee.ember)

                Text("Waiting for sign-in…")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textTertiary)

                QuietButton(title: "Reopen Plex Sign-In", systemImage: "safari") {
                    presentWebAuth()
                }

                Spacer()

                Button("Cancel") { auth.cancelSignIn() }
                    .font(.marqueeUI(15, weight: .medium))
                    .foregroundStyle(marquee.textSecondary)
                    .padding(.bottom, 24)
            }
            .padding()
        }
        .onAppear { presentWebAuth() }
    }

    private func presentWebAuth() {
        // Plex completes PIN sign-in through polling, without a callback redirect.
        let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: nil) { _, _ in }
        session.presentationContextProvider = sessionPresenter
        session.prefersEphemeralWebBrowserSession = false
        if !session.start() {
            UIApplication.shared.open(authURL)
        }
        webAuthSession = session
    }
}
