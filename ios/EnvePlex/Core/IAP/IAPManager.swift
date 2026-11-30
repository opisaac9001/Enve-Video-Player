import Foundation
import StoreKit

@MainActor
@Observable
final class IAPManager {
    static let shared = IAPManager()

    static let tipProductIDs = [
        "com.envevideoplayer.tip.coffee",
        "com.envevideoplayer.tip.generousCoffee",
        "com.envevideoplayer.tip.veryGenerous",
        "com.envevideoplayer.tip.extremelyGenerous"
    ]

    var products: [Product] = []
    var isLoading = false
    var lastLoadError: String?

    @ObservationIgnored private var updateListenerTask: Task<Void, Error>?

    private init() {
        updateListenerTask = listenForTransactions()
    }

    deinit {
        updateListenerTask?.cancel()
    }

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            products = try await Product.products(for: Self.tipProductIDs)
            lastLoadError = nil
        } catch {
            lastLoadError = error.localizedDescription
        }
    }

    func resolvedProduct(for productID: String) -> Product? {
        products.first { $0.id == productID }
    }

    func purchaseTip(productID: String) async throws {
        if resolvedProduct(for: productID) == nil { await loadProducts() }
        guard let product = resolvedProduct(for: productID) else {
            throw StoreError.productNotFound
        }
        isLoading = true
        defer { isLoading = false }
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            let transaction = try Self.checkVerified(verification)
            await transaction.finish()
        case .userCancelled:
            throw StoreError.userCancelled
        case .pending:
            throw StoreError.pending
        @unknown default:
            throw StoreError.unknown
        }
    }

    private func listenForTransactions() -> Task<Void, Error> {
        Task.detached {
            for await result in Transaction.updates {
                if let transaction = try? Self.checkVerified(result) {
                    await transaction.finish()
                }
            }
        }
    }

    private nonisolated static func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified: throw StoreError.failedVerification
        case .verified(let safe): return safe
        }
    }
}

enum StoreError: LocalizedError {
    case failedVerification
    case userCancelled
    case pending
    case productNotFound
    case unknown

    var errorDescription: String? {
        switch self {
        case .failedVerification: return "Transaction verification failed."
        case .userCancelled:      return "Purchase was cancelled."
        case .pending:            return "Purchase is pending approval."
        case .productNotFound:    return "Product could not be loaded from the App Store."
        case .unknown:            return "An unknown error occurred."
        }
    }
}
