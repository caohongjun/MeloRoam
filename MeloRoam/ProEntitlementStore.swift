import Foundation
import Observation
import StoreKit
import MeloRoamCore

struct PaywallPresentationContext: Identifiable {
    let id = UUID()
    let reason: ProUpgradeReason
    let detailMessage: String?
    let selectedCount: Int?
    let previewTheme: AppColorThemeOption?
    let restoreOnOpen: Bool
    let onFreeImport: (@MainActor () -> Void)?
    let onUnlocked: (@MainActor () -> Void)?
}

@MainActor
@Observable
final class ProEntitlementStore {
    static let productID = "app.meloroam.music.pro.lifetime"
    /// Fixed one-time price shown before StoreKit finishes loading, and used by the paywall CTA.
    static let fixedDisplayPrice = "$6.99"
    private static let verifiedProKey = "hasVerifiedLifetimePro"

    private(set) var status: ProEntitlementStatus {
        didSet {
            if oldValue != status { onStatusChanged?() }
        }
    }
    @ObservationIgnored var onStatusChanged: (@MainActor () -> Void)?
    private(set) var product: Product?
    private(set) var isLoadingProduct = false
    private(set) var productLoadFailed = false
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var isPendingPurchase = false
    private(set) var statusMessage: String?
    private(set) var statusIsError = false
    private(set) var paywallContext: PaywallPresentationContext?
    // Deliberately in memory only. This grants no access to folders or external links.
    private(set) var appStoreAccessAllowed = false
    func allowAppStoreAccess() { appStoreAccessAllowed = true }

    private(set) var restored = false
    var busy: Bool { isLoadingProduct || isPurchasing || isRestoring }
    @ObservationIgnored private var afterDismissal: (@MainActor () -> Void)?

    @ObservationIgnored private var transactionUpdatesTask: Task<Void, Never>?

    init() {
        status = UserDefaults.standard.bool(forKey: Self.verifiedProKey) ? .pro : .free
    }

    var isPro: Bool { status.isPro }
    var displayPrice: String? { product?.displayPrice }

    /// Start StoreKit only after the user confirms an App Store action.
    private func startListening() {
        guard transactionUpdatesTask == nil else { return }
        transactionUpdatesTask = Task { [weak self] in
            for await verification in Transaction.updates {
                await self?.handleTransactionUpdate(verification)
            }
        }
    }

    func loadPurchaseOptions() async {
        guard appStoreAccessAllowed, !busy else { return }
        clearStatusMessage()
        startListening()
        isLoadingProduct = true
        defer { isLoadingProduct = false }
        await refreshEntitlements()
        if isPro {
            restored = true
        } else if status != .unknown {
            await loadProduct()
        }
    }

    private func loadProduct() async {
        productLoadFailed = false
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

    private func refreshEntitlements() async {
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
                hadVerifiedInSession: isPro
            )
        )
        status = resolved
        switch resolved {
        case .pro:
            UserDefaults.standard.set(true, forKey: Self.verifiedProKey)
            isPendingPurchase = false
        case .free:
            UserDefaults.standard.removeObject(forKey: Self.verifiedProKey)
        case .unknown, .checking:
            break
        }
    }

    func purchase() async {
        guard appStoreAccessAllowed, !busy, !isPendingPurchase, status == .free else { return }
        if product == nil {
            await loadPurchaseOptions()
        }
        guard status == .free, let product else {
            if statusMessage == nil {
                statusMessage = L("Unable to load App Store price.")
                statusIsError = true
            }
            return
        }
        startListening()
        statusMessage = nil
        statusIsError = false
        isPendingPurchase = false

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
                    if !isPro {
                        status = .unknown
                        statusMessage = L("Unable to verify purchase status. Please try again later.")
                        statusIsError = true
                    }
                case .unverified:
                    if !isPro { status = .unknown }
                    statusMessage = L("Your purchase could not be verified. Please try restoring purchases.")
                    statusIsError = true
                }
            case .userCancelled:
                statusMessage = L("Purchase cancelled. Your selection is unchanged.")
            case .pending:
                isPendingPurchase = true
                statusMessage = L("Purchase is pending approval. Pro will unlock automatically once approved.")
                statusIsError = false
            @unknown default:
                statusMessage = L("The purchase could not be completed. Please try again.")
                statusIsError = true
            }
        } catch {
            statusMessage = L("Purchase failed. Please try again.")
            statusIsError = true
        }
    }

    func restorePurchases() async {
        guard appStoreAccessAllowed, !busy else { return }
        startListening()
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
                restored = true
                statusMessage = L("MeloRoam Pro has been restored.")
                statusIsError = false
            case .free:
                statusMessage = L("No previous MeloRoam Pro purchase was found for this Apple Account.")
                statusIsError = false
            case .unknown:
                statusMessage = L("Unable to verify purchase status. Please try again later.")
                statusIsError = true
            case .checking:
                break
            }
        } catch {
            if !isPro {
                status = .unknown
            }
            statusMessage = L("Couldn’t restore purchases. Check your connection and try again.")
            statusIsError = true
        }
    }

    func presentPaywall(
        _ reason: ProUpgradeReason, detailMessage: String? = nil, selectedCount: Int? = nil,
        previewTheme: AppColorThemeOption? = nil, restoreOnOpen: Bool = false,
        allowFreeImport: Bool = false, onUnlocked: (@MainActor () -> Void)? = nil
    ) {
        guard paywallContext == nil, !busy else { return }
        restored = false
        clearStatusMessage()
        paywallContext = PaywallPresentationContext(
            reason: reason, detailMessage: detailMessage, selectedCount: selectedCount, previewTheme: previewTheme,
            restoreOnOpen: restoreOnOpen, onFreeImport: allowFreeImport ? onUnlocked : nil, onUnlocked: onUnlocked)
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
        case .unverified(let transaction, _):
            if transaction.productID == Self.productID, !isPro {
                status = .unknown
            }
        }
    }

    // A follow-up picker or alert must wait for the sheet to leave the hierarchy.
    func finishPaywall(_ id: UUID, freeImport: Bool = false) {
        guard let context = paywallContext, context.id == id, !busy else { return }
        guard isPro || freeImport else { return }
        afterDismissal = freeImport ? context.onFreeImport : context.onUnlocked
        dismissPaywall()
    }

    func paywallDidDismiss() {
        let action = afterDismissal
        afterDismissal = nil
        action?()
    }
}
