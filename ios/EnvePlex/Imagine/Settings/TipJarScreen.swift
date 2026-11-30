import SwiftUI
import StoreKit

struct TipJarScreen: View {
    private let iap = IAPManager.shared
    @State private var selectedAmount: TipAmount?
    @State private var isPurchasing = false
    @State private var purchaseError: String?
    @State private var showingThankYou = false

    enum TipAmount: String, CaseIterable {
        case small      = "$0.99"
        case medium     = "$2.99"
        case large      = "$4.99"
        case generous   = "$9.99"

        var icon: String {
            switch self {
            case .small:    return "cup.and.saucer.fill"
            case .medium:   return "mug.fill"
            case .large:    return "heart.fill"
            case .generous: return "star.fill"
            }
        }

        var title: String {
            switch self {
            case .small:    return "Coffee"
            case .medium:   return "Generous Coffee"
            case .large:    return "Very Generous"
            case .generous: return "Extremely Generous"
            }
        }

        var description: String {
            switch self {
            case .small:    return "Buy me a coffee"
            case .medium:   return "Buy me a fancy coffee"
            case .large:    return "Support development"
            case .generous: return "Amazing support!"
            }
        }

        var productID: String {
            IAPManager.tipProductIDs[
                TipAmount.allCases.firstIndex(of: self)!
            ]
        }
    }

    @Environment(\.marquee) private var marquee

    var body: some View {
        MarqueeSettingsLayout(title: "Tip Jar") {
            MarqueeSettingsHero(
                title: "Tip Jar",
                subtitle: "Support the development of Enve Video Player.",
                badge: "100% optional"
            )

            MarqueeSettingsCard {
                HStack(spacing: 12) {
                    MarqueeIconCircle(systemName: "heart.circle.fill", size: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Support Development")
                            .font(.marqueeUI(16, weight: .semibold))
                            .foregroundStyle(marquee.text)
                        Text("Help keep Enve Video Player growing")
                            .font(.marqueeUI(13))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
                Text("Your tips help support the continued development of Enve Video Player. Every contribution helps me dedicate more time to adding new features, fixing bugs, and making Enve the best video player it can be.")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .lineSpacing(2)
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(title: "Choose an Amount")
                VStack(spacing: 12) {
                    ForEach(TipAmount.allCases, id: \.self) { amount in
                        tipButton(for: amount)
                    }
                }
            }

            MarqueeSettingsCard {
                HStack(spacing: 12) {
                    Image(systemName: "info.circle.fill")
                        .font(.marqueeUI(20))
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tips are optional")
                            .font(.marqueeUI(14, weight: .semibold))
                            .foregroundStyle(marquee.text)
                        Text("All features remain free regardless of tipping")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
                MarqueeDivider()
                VStack(alignment: .leading, spacing: 8) {
                    tipInfoRow(icon: "checkmark.circle.fill", text: "One-time payment (not a subscription)", color: marquee.statusOK)
                    tipInfoRow(icon: "lock.fill",             text: "Secure payment via Apple",               color: .blue)
                    tipInfoRow(icon: "heart.fill",            text: "100% goes toward development",           color: .pink)
                }
            }
        }
        .alert("Thank You!", isPresented: $showingThankYou) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Thank you so much for your generous support! It means the world and helps keep Enve Video Player development going strong.")
        }
        .alert("Purchase Error", isPresented: Binding(
            get: { purchaseError != nil },
            set: { if !$0 { purchaseError = nil } }
        )) {
            Button("OK", role: .cancel) { purchaseError = nil }
        } message: {
            Text(purchaseError ?? "An unknown error occurred.")
        }
        .onAppear {
            Task { await iap.loadProducts() }
        }
    }

    private func tipButton(for amount: TipAmount) -> some View {
        Button {
            Task { await purchase(amount) }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(marquee.emberSoft)
                        .frame(width: 44, height: 44)
                    if isPurchasing && selectedAmount == amount {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: marquee.ember))
                    } else {
                        Image(systemName: amount.icon)
                            .font(.marqueeUI(19, weight: .medium))
                            .foregroundStyle(marquee.ember)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(amount.title)
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.text)
                    Text(amount.description)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
                Spacer()
                Text(iap.resolvedProduct(for: amount.productID)?.displayPrice ?? amount.rawValue)
                    .font(.marqueeUI(16, weight: .bold))
                    .foregroundStyle(marquee.ember)
            }
            .padding(12)
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusInner),
                    fill: marquee.bgSunken.opacity(marquee.isInk ? 0.6 : 1),
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
        }
        .buttonStyle(PressableStyle())
        .disabled(isPurchasing)
    }

    private func purchase(_ amount: TipAmount) async {
        isPurchasing = true
        selectedAmount = amount
        purchaseError = nil
        defer { isPurchasing = false }
        do {
            try await iap.purchaseTip(productID: amount.productID)
            showingThankYou = true
        } catch let error as StoreError {
            if case .userCancelled = error { return }
            purchaseError = error.localizedDescription
        } catch {
            purchaseError = error.localizedDescription
        }
    }

    private func tipInfoRow(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.marqueeUI(12))
                .foregroundStyle(color)
                .frame(width: 20)
            Text(text)
                .font(.marqueeUI(12))
                .foregroundStyle(marquee.textSecondary)
            Spacer()
        }
    }
}
