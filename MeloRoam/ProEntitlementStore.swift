import Foundation
import Observation
import StoreKit
import MeloRoamCore

struct PaywallPresentationContext: Identifiable {
    let id = UUID()
    let reason: ProUpgradeReason
    let detailMessage: String?
    let onUnlocked: (@MainActor () -> Void)?
}

@MainActor
@Observable
final class ProEntitlementStore {
    static let productID = "app.meloroam.music.pro.lifetime"

    private(set) var status: ProEntitlementStatus = .checking
    private(set) var product: Product?
    private(set) var isLoadingProduct = false
    private(set) var productLoadFailed = false
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var isPendingPurchase = false
    private(set) var statusMessage: String?
    private(set) var statusIsError = false
    var paywallContext: PaywallPresentationContext?

    /// Tracks whether StoreKit verified an active entitlement during this process so transient
    /// product fetch or network failures never silently downgrade an active offline Pro user.
    @ObservationIgnored private var hasVerifiedEntitlementThisSession = false
    @ObservationIgnored private var transactionUpdatesTask: Task<Void, Never>?
    @ObservationIgnored private var started = false

    var isPro: Bool { status.isPro }
    var displayPrice: String? { product?.displayPrice }

    func start() {
        guard !started else { return }
        started = true
        transactionUpdatesTask = Task { [weak self] in
            for await verification in Transaction.updates {
                await self?.handleTransactionUpdate(verification)
            }
        }
        Task {
            await refreshEntitlements()
            await loadProduct()
        }
    }

    func handleSceneDidBecomeActive() {
        Task {
            await refreshEntitlements()
            if product == nil && !isLoadingProduct {
                await loadProduct()
            }
        }
    }

    func loadProduct() async {
        guard !isLoadingProduct else { return }
        isLoadingProduct = true
        productLoadFailed = false
        defer { isLoadingProduct = false }
        do {
            let products = try await Product.products(for: [Self.productID])
            if let loaded = products.first(where: { $0.id == Self.productID }) {
                product = loaded
                productLoadFailed = false
            } else {
                product = nil
                productLoadFailed = true
            }
        } catch {
            if product == nil {
                productLoadFailed = true
            }
        }
    }

    func refreshEntitlements() async {
        var foundVerifiedActive = false
        var sawUnverifiedFailure = false
        var sawRevocation = false

        for await verification in Transaction.currentEntitlements {
            switch verification {
            case .verified(let transaction):
                guard transaction.productID == Self.productID else { continue }
                if transaction.revocationDate != nil || transaction.isUpgraded {
                    sawRevocation = true
                } else {
                    foundVerifiedActive = true
                }
            case .unverified(let transaction, _):
                if transaction.productID == Self.productID {
                    sawUnverifiedFailure = true
                }
            }
        }

        let resolved = EntitlementStateResolver.resolve(
            .init(
                foundVerifiedActive: foundVerifiedActive,
                sawRevocation: sawRevocation,
                sawUnverifiedFailure: sawUnverifiedFailure,
                hadVerifiedInSession: hasVerifiedEntitlementThisSession
            )
        )
        status = resolved
        switch resolved {
        case .pro:
            hasVerifiedEntitlementThisSession = true
            isPendingPurchase = false
        case .free:
            hasVerifiedEntitlementThisSession = false
        case .unknown, .checking:
            break
        }
    }

    func purchase() async {
        guard !isPurchasing, !isRestoring else { return }
        statusMessage = nil
        statusIsError = false
        isPendingPurchase = false

        if product == nil {
            await loadProduct()
        }
        guard let product else {
            statusMessage = String(localized: "Unable to load purchase details. Check your connection and try again.")
            statusIsError = true
            return
        }

        isPurchasing = true
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    guard transaction.productID == Self.productID, transaction.revocationDate == nil else {
                        await transaction.finish()
                        await refreshEntitlements()
                        return
                    }
                    await transaction.finish()
                    await refreshEntitlements()
                    completeUnlockIfNeeded()
                case .unverified:
                    statusMessage = String(
                        localized: "Your purchase could not be verified. Please try restoring purchases.")
                    statusIsError = true
                }
            case .userCancelled:
                break
            case .pending:
                isPendingPurchase = true
                statusMessage = String(
                    localized: "Purchase is pending approval. Pro will unlock automatically once approved.")
                statusIsError = false
            @unknown default:
                statusMessage = String(localized: "The purchase could not be completed. Please try again.")
                statusIsError = true
            }
        } catch {
            statusMessage = String(localized: "Purchase failed. Please try again.")
            statusIsError = true
        }
    }

    func restorePurchases() async {
        guard !isRestoring, !isPurchasing else { return }
        isRestoring = true
        statusMessage = nil
        statusIsError = false
        defer { isRestoring = false }

        do {
            try await StoreKit.AppStore.sync()
            await refreshEntitlements()
            switch status {
            case .pro:
                isPendingPurchase = false
                statusMessage = String(localized: "MeloRoam Pro has been restored.")
                statusIsError = false
                completeUnlockIfNeeded()
            case .free:
                statusMessage = String(localized: "No previous MeloRoam Pro purchase was found for this Apple Account.")
                statusIsError = false
            case .unknown:
                statusMessage = String(localized: "Unable to verify purchase status. Please try again later.")
                statusIsError = true
            case .checking:
                break
            }
        } catch {
            if !hasVerifiedEntitlementThisSession && status != .pro {
                status = .unknown
            }
            statusMessage = String(localized: "Couldn’t restore purchases. Check your connection and try again.")
            statusIsError = true
        }
    }

    func presentPaywall(
        _ reason: ProUpgradeReason, detailMessage: String? = nil, onUnlocked: (@MainActor () -> Void)? = nil
    ) {
        statusMessage = nil
        statusIsError = false
        paywallContext = PaywallPresentationContext(
            reason: reason, detailMessage: detailMessage, onUnlocked: onUnlocked)
        if product == nil && !isLoadingProduct {
            Task { await loadProduct() }
        }
    }

    func dismissPaywall() {
        paywallContext = nil
        statusMessage = nil
        statusIsError = false
    }

    func clearStatusMessage() {
        statusMessage = nil
        statusIsError = false
    }

    private func handleTransactionUpdate(_ verification: VerificationResult<Transaction>) async {
        switch verification {
        case .verified(let transaction):
            guard transaction.productID == Self.productID else {
                await transaction.finish()
                return
            }
            await transaction.finish()
            await refreshEntitlements()
            if status == .pro {
                completeUnlockIfNeeded()
            }
        case .unverified(let transaction, _):
            if transaction.productID == Self.productID, !hasVerifiedEntitlementThisSession {
                status = .unknown
            }
        }
    }

    private func completeUnlockIfNeeded() {
        guard status == .pro, let context = paywallContext else { return }
        let continuation = context.onUnlocked
        paywallContext = nil
        statusMessage = nil
        statusIsError = false
        continuation?()
    }
}
