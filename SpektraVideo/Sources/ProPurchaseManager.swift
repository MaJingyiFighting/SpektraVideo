import Foundation
import StoreKit
import SwiftUI
import UIKit

#if APP_STORE
import OSLog

@MainActor
final class ProPurchaseManager: ObservableObject {
    static let shared = ProPurchaseManager()
    static let productID = "ltd.theonly.negative.cam.pro_creator"
    static let gitHubRepositoryURL = URL(string: "https://github.com/MaJingyiFighting/SpektraVideo")!
    private static let cacheKey = "spektravideo.pro_creator.unlocked"
    private static let logger = Logger(subsystem: "ltd.theonly.negative.cam", category: "Purchases")

    @Published var isProUnlocked = false
    @Published private(set) var product: Product?
    @Published private(set) var isLoadingProduct = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var storefrontRevision: Int = 0

    private var knownStorefrontID: String?
    private var loadedStorefrontID: String?
    private var updatesTask: Task<Void, Never>?
    private var storefrontTask: Task<Void, Never>?
    private var foregroundObserver: NSObjectProtocol?

    private init() {
        isProUnlocked = UserDefaults.standard.bool(forKey: Self.cacheKey)
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result,
                   transaction.productID == Self.productID {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
        storefrontTask = Task { [weak self] in
            for await storefront in Storefront.updates {
                guard let self else { return }
                await self.handleStorefrontChange(storefront)
            }
        }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.syncStorefrontAndEntitlements()
            }
        }
        Task { [weak self] in
            await self?.syncStorefrontAndEntitlements()
        }
    }

    var displayPrice: String? {
        product?.displayPrice
    }

    private func handleStorefrontChange(_ storefront: Storefront) async {
        Self.logger.info("Storefront changed: country=\(storefront.countryCode, privacy: .public) id=\(storefront.id, privacy: .public)")
        let changed = (knownStorefrontID != nil && knownStorefrontID != storefront.id)
            || (loadedStorefrontID != nil && loadedStorefrontID != storefront.id)
        knownStorefrontID = storefront.id
        if changed {
            product = nil
            loadedStorefrontID = nil
            statusMessage = nil
            storefrontRevision &+= 1
        }
        await refreshEntitlements()
    }

    func syncStorefrontAndEntitlements() async {
        let currentStorefront = await Storefront.current
        let currentID = currentStorefront?.id
        let changed = (knownStorefrontID != nil && knownStorefrontID != currentID)
            || (loadedStorefrontID != nil && loadedStorefrontID != currentID)
        knownStorefrontID = currentID
        if changed {
            Self.logger.info("Storefront changed on foreground: cached=\(self.loadedStorefrontID ?? "nil", privacy: .public) current=\(currentID ?? "nil", privacy: .public)")
            product = nil
            loadedStorefrontID = nil
            statusMessage = nil
            storefrontRevision &+= 1
        }
        await refreshEntitlements()
    }

    func fetchProduct() async {
        guard !isLoadingProduct else { return }
        isLoadingProduct = true
        statusMessage = nil
        defer { isLoadingProduct = false }
        do {
            let currentStorefront = await Storefront.current
            let currentID = currentStorefront?.id
            knownStorefrontID = currentID
            if let loadedStorefrontID, loadedStorefrontID != currentID {
                product = nil
                self.loadedStorefrontID = nil
            }
            let products = try await Product.products(for: [Self.productID])
            if let matched = products.first(where: { $0.id == Self.productID }) {
                product = matched
                loadedStorefrontID = currentID
                let sfCountry = currentStorefront?.countryCode ?? "unknown"
                let sfCurrency = currentStorefront?.currency?.identifier ?? "unknown"
                let prodCurrency = matched.priceFormatStyle.currencyCode
                Self.logger.info("StoreKit product loaded: \(Self.productID, privacy: .public) price=\(matched.displayPrice, privacy: .public) prodCurrency=\(prodCurrency, privacy: .public) storefront=\(sfCountry, privacy: .public)/\(sfCurrency, privacy: .public)")
            } else {
                product = nil
                loadedStorefrontID = nil
                statusMessage = String(localized: "This purchase is currently unavailable. Please try again later.")
                Self.logger.error("StoreKit product unavailable: \(Self.productID, privacy: .public) storefront=\(currentStorefront?.countryCode ?? "unknown", privacy: .public)")
            }
        } catch {
            product = nil
            loadedStorefrontID = nil
            statusMessage = error.localizedDescription
            Self.logger.error("StoreKit product request failed: \(String(describing: error), privacy: .private)")
        }
    }

    func refreshEntitlements() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                unlocked = true
                Self.logger.info("Active entitlement verified: env=\(transaction.environment.rawValue, privacy: .public) storefront=\(transaction.storefront.countryCode, privacy: .public)")
                break
            }
        }
        setUnlocked(unlocked)
    }

    func purchase(onSuccess: (() -> Void)? = nil) {
        guard !isPurchasing else { return }
        guard AppStore.canMakePayments else {
            statusMessage = String(localized: "In-app purchases are not allowed on this device.")
            return
        }
        isPurchasing = true
        statusMessage = nil

        Task {
            defer { isPurchasing = false }
            do {
                let currentStorefrontID = await Storefront.current?.id
                if product == nil || loadedStorefrontID != currentStorefrontID {
                    await fetchProduct()
                }
                guard let product else { return }
                let result: Product.PurchaseResult
                if let scene = Self.activeWindowScene() {
                    result = try await product.purchase(confirmIn: scene)
                } else {
                    result = try await product.purchase()
                }
                switch result {
                case .success(let verification):
                    switch verification {
                    case .verified(let transaction):
                        await transaction.finish()
                        guard transaction.productID == Self.productID, transaction.revocationDate == nil else {
                            await refreshEntitlements()
                            return
                        }
                        setUnlocked(true)
                        Self.logger.info("StoreKit purchase verified: \(Self.productID, privacy: .public) env=\(transaction.environment.rawValue, privacy: .public) storefront=\(transaction.storefront.countryCode, privacy: .public)")
                        onSuccess?()
                    case .unverified(_, let error):
                        statusMessage = String(localized: "Could not verify the purchase.")
                        Self.logger.error("StoreKit purchase unverified: \(String(describing: error), privacy: .private)")
                    }
                case .userCancelled:
                    return
                case .pending:
                    statusMessage = String(localized: "Purchase is awaiting approval.")
                @unknown default:
                    statusMessage = String(localized: "Could not verify the purchase.")
                }
            } catch {
                if case StoreKitError.userCancelled = error { return }
                statusMessage = error.localizedDescription
                Self.logger.error("StoreKit purchase failed: \(String(describing: error), privacy: .private)")
            }
        }
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    func restore(onSuccess: (() -> Void)? = nil) {
        guard !isPurchasing else { return }
        isPurchasing = true
        statusMessage = nil

        Task {
            defer { isPurchasing = false }
            do {
                try await AppStore.sync()
                await refreshEntitlements()
                if isProUnlocked {
                    statusMessage = String(localized: "Pro purchase restored.")
                    onSuccess?()
                } else {
                    statusMessage = String(localized: "No purchase was found for this Apple Account.")
                }
            } catch {
                if case StoreKitError.userCancelled = error { return }
                statusMessage = error.localizedDescription
                Self.logger.error("StoreKit restore failed: \(String(describing: error), privacy: .private)")
            }
        }
    }

    private func setUnlocked(_ unlocked: Bool) {
        isProUnlocked = unlocked
        UserDefaults.standard.set(unlocked, forKey: Self.cacheKey)
    }
}

struct ProPaywallModalView: View {
    @ObservedObject var purchaseManager: ProPurchaseManager
    let accent: Color
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            cardContent
                .frame(maxWidth: 460)
                .padding(.horizontal, 26)
        }
        .task(id: purchaseManager.storefrontRevision) {
            await purchaseManager.fetchProduct()
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        let inner = VStack(spacing: 22) {
            // 顶部：右上角轻量关闭按钮 + 居中标题
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 6) {
                    Text("SpektraVideo Pro")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)

                    Text(String(localized: "One-time purchase · Lifetime access"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.56))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
            }

            // 中部：三项核心 Pro 权益
            VStack(alignment: .leading, spacing: 18) {
                featureItem(
                    icon: "film",
                    title: String(localized: "135 Sprocket & 120 Film Borders"),
                    subtitle: String(localized: "Live viewfinder framing, photo capture, and imported RAW prints.")
                )

                featureItem(
                    icon: "square.and.arrow.up",
                    title: String(localized: "Export presets for 7 social platforms"),
                    subtitle: String(localized: "Xiaohongshu · WeChat · Weibo · Qzone · Instagram · TikTok")
                )

                featureItem(
                    icon: "film.stack",
                    title: String(localized: "Save processed and original files"),
                    subtitle: String(localized: "Keep DNG originals with photos and Log originals with videos.")
                )
            }
            .padding(.horizontal, 6)

            if let msg = purchaseManager.statusMessage {
                Text(msg)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(accent)
                    .multilineTextAlignment(.center)
            }

            // 底部：胶囊主按钮 + 恢复购买 + 开源自构建跳转说明
            VStack(spacing: 14) {
                Button(action: {
                    if purchaseManager.product == nil {
                        Task { await purchaseManager.fetchProduct() }
                    } else {
                        purchaseManager.purchase {
                            onClose()
                        }
                    }
                }) {
                    HStack(spacing: 8) {
                        if purchaseManager.isPurchasing || purchaseManager.isLoadingProduct {
                            ProgressView()
                                .tint(.black)
                                .scaleEffect(0.85)
                        }
                        Text(purchaseManager.isLoadingProduct
                             ? String(localized: "Loading price…")
                             : purchaseManager.displayPrice.map { String(format: NSLocalizedString("%@ Lifetime Unlock", comment: ""), $0) }
                               ?? String(localized: "Try Again"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.black)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .allowsTightening(true)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Color.white, in: Capsule())
                }
                .disabled(purchaseManager.isPurchasing || purchaseManager.isLoadingProduct)

                Button(action: {
                    purchaseManager.restore {
                        onClose()
                    }
                }) {
                    Text(String(localized: "Restore Purchases"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.56))
                }

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 0.5)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)

                Button(action: {
                    UIApplication.shared.open(ProPurchaseManager.gitHubRepositoryURL, options: [:], completionHandler: nil)
                }) {
                    Text(openSourceGitHubNote)
                        .font(.system(size: 11.5, weight: .regular))
                        .multilineTextAlignment(.center)
                        .lineSpacing(2.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.plain)

                Button(action: {
                    CompanionAppLauncher.shared.openNegativeStudio(campaign: "spektravideo_inapp_paywall")
                }) {
                    Text(String(localized: "Shooting real film? Explore NegativeStudio →"))
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(.white.opacity(0.38))
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 24)

        let adaptiveBody = ViewThatFits(in: .vertical) {
            inner
            ScrollView(.vertical, showsIndicators: false) {
                inner
            }
            .frame(maxHeight: 540)
        }

        if #available(iOS 26.0, *) {
            adaptiveBody
                .glassEffect(.regular, in: .rect(cornerRadius: 34))
                .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
        } else {
            adaptiveBody
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.45), radius: 28, y: 12)
        }
    }

    private var openSourceGitHubNote: AttributedString {
        let token = "GitHub ↗"
        let template = NSLocalizedString(
            "All paid feature source code is free on %@. On a tight budget, build from source — or purchase directly to support the open-source developer.",
            comment: ""
        )
        let full = String(format: template, token)
        var attr = AttributedString(full)
        attr.foregroundColor = .white.opacity(0.48)
        if let range = attr.range(of: token) {
            attr[range].foregroundColor = .white.opacity(0.84)
            attr[range].underlineStyle = .single
        }
        return attr
    }

    private func featureItem(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .frame(width: 26, height: 26)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)

                Text(subtitle)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.white.opacity(0.58))
                    .fixedSize(horizontal: false, vertical: true)
                    .minimumScaleFactor(0.85)
            }
        }
    }
}
#else
@MainActor
final class ProPurchaseManager: ObservableObject {
    static let shared = ProPurchaseManager()
    let isProUnlocked = true

    private init() {}
}
#endif

// MARK: - 同源实体胶片暗房 NegativeStudio 轻量拉起器（已装直达 App，未装原生 SKStoreProductViewController）

@MainActor
final class CompanionAppLauncher: NSObject, SKStoreProductViewControllerDelegate {
    static let shared = CompanionAppLauncher()

    static let negativeAppStoreID = 6836234348
    private static let negativeURLScheme = URL(string: "negativestudio://")!
    private static let negativeAppStoreURL = URL(string: "https://apps.apple.com/app/id6836234348")!
    #if !APP_STORE
    private static let negativeWebURL = URL(string: "https://negative.theonly.ltd/?utm_source=spektravideo&utm_medium=opensource_app")!
    #endif

    private override init() {
        super.init()
    }

    func openNegativeStudio(campaign: String) {
        UIApplication.shared.open(Self.negativeURLScheme, options: [:]) { [weak self] opened in
            guard !opened else { return }
            Task { @MainActor in
                self?.presentNegativeStudioStoreSheet(campaign: campaign)
            }
        }
    }

    private func presentNegativeStudioStoreSheet(campaign: String) {
        guard let presenter = Self.topViewController() else {
            openFallbackURL()
            return
        }

        let storeVC = SKStoreProductViewController()
        storeVC.delegate = self
        let parameters: [String: Any] = [
            SKStoreProductParameterITunesItemIdentifier: NSNumber(value: Self.negativeAppStoreID),
            SKStoreProductParameterCampaignToken: campaign
        ]

        presenter.present(storeVC, animated: true)
        storeVC.loadProduct(withParameters: parameters) { [weak self, weak storeVC] success, _ in
            guard !success else { return }
            Task { @MainActor in
                storeVC?.dismiss(animated: true) {
                    self?.openFallbackURL()
                }
            }
        }
    }

    private func openFallbackURL() {
        #if APP_STORE
        UIApplication.shared.open(Self.negativeAppStoreURL, options: [:], completionHandler: nil)
        #else
        UIApplication.shared.open(Self.negativeWebURL, options: [:], completionHandler: nil)
        #endif
    }

    nonisolated func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
        Task { @MainActor in
            viewController.dismiss(animated: true)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let root = scenes.first?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}

// MARK: - 关于 SpektraVideo 与同源暗房静默卡片

struct AboutSpektraVideoModalView: View {
    let accent: Color
    let onClose: () -> Void

    private var appVersionText: String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1"
        return "v\(shortVersion)"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            cardContent
                .frame(maxWidth: 360)
                .padding(.horizontal, 22)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    @ViewBuilder
    private var cardContent: some View {
        let inner = VStack(spacing: 22) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("SpektraVideo")
                            .font(.system(size: 21, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                        Text(appVersionText)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.48))
                    }

                    Text(String(localized: "81-Band Spectral Film Camera"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.58))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
            }

            // 同源实体胶片暗房卡片（克制静默展示）
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image("NegativeStudioIcon")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text("NegativeStudio")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Text(String(localized: "Companion Darkroom"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(accent)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Button(action: {
                        CompanionAppLauncher.shared.openNegativeStudio(campaign: "spektravideo_inapp_about")
                    }) {
                        Text(String(localized: "Open"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.white, in: Capsule())
                    }
                }

                Divider()
                    .background(Color.white.opacity(0.1))

                VStack(alignment: .leading, spacing: 9) {
                    companionFeatureRow(icon: "dial.medium", title: String(localized: "Light meter · Distance scale"))
                    companionFeatureRow(icon: "camera.viewfinder", title: String(localized: "48MP RAW scanning"))
                    companionFeatureRow(icon: "film", title: String(localized: "Negative inversion"))
                    companionFeatureRow(icon: "arrow.triangle.2.circlepath", title: String(localized: "Cross-Film Re-emulation"))
                    companionFeatureRow(icon: "photo.artframe", title: String(localized: "Paper Print Simulation"))
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6)
            )

            Text(String(localized: "Open-source under GPL-3.0-or-later & CC BY-SA 4.0. Built on spektrafilm and SpektraLab."))
                .font(.system(size: 11.5, weight: .regular))
                .foregroundColor(.white.opacity(0.44))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 26)

        if #available(iOS 26.0, *) {
            inner
                .glassEffect(.regular, in: .rect(cornerRadius: 34))
                .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
        } else {
            inner
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.45), radius: 28, y: 12)
        }
    }

    private func companionFeatureRow(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(accent.opacity(0.9))
                .frame(width: 16, alignment: .center)

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.84))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}
