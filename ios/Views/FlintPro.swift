import StoreKit
import SwiftUI

/// Flint Pro, shared by iPhone and Mac: 20 brainstorms a day instead of one, and new ideas stay at the top for 24 hours.
/// Both happen on the server, so a purchase belongs to the signed-in account and works on the web too.
enum FlintPro {
    static let ids = ["com.heyitsmejosh.spark.pro.yearly", "com.heyitsmejosh.spark.pro.monthly"]
    static let words = "20 brainstorms a day instead of one, and your new ideas stay at the top of the feed for 24 hours."

    /// Hands any App Store purchase to the server, then takes its answer. Nil when it can't be reached.
    static func check() async -> ProStatus? {
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let tx) = result, ids.contains(tx.productID), tx.revocationDate == nil else { continue }
            if let status = try? await SparkAPI.shared.sendPurchase(result.jwsRepresentation) { return status }
        }
        return try? await SparkAPI.shared.proStatus()
    }
}

struct ProStatus: Decodable, Sendable {
    let isPro: Bool
    let source: String?
}

extension View {
    /// Keeps `appState.pro` right: at launch, when the account changes, and on renewals and Ask to Buy approvals.
    func tracksPro(_ appState: AppState) -> some View {
        task(id: appState.user?.userId) {
            appState.pro = nil
            guard appState.isLoggedIn else { return }
            appState.pro = await FlintPro.check()
            for await update in StoreKit.Transaction.updates {
                if case .verified(let tx) = update { await tx.finish() }
                appState.pro = await FlintPro.check() ?? appState.pro
            }
        }
    }
}

/// Apple draws the plans, the trial line, Restore and the terms.
struct FlintProView: View {
    var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(productIDs: FlintPro.ids) {
            VStack(spacing: 12) {
                Image(systemName: "lightbulb.max")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.sparkBlue)
                    .accessibilityHidden(true)
                Text("Flint Pro").font(.largeTitle.bold())
                Text(FlintPro.words)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Text("Reading, posting, voting and comments stay free.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .subscriptionStoreControlStyle(.picker)
        .subscriptionStoreButtonLabel(.multiline)
        .subscriptionStorePolicyDestination(url: URL(string: "https://flint.jaybulb.com/support.html#privacy")!, for: .privacyPolicy)
        .subscriptionStorePolicyDestination(url: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!, for: .termsOfService)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .cancellation)
        .tint(.sparkBlue)
        .onInAppPurchaseCompletion { _, result in
            guard case .success(.success(let purchase)) = result, case .verified(let tx) = purchase else { return }
            // Tell the server before finishing: an unfinished purchase comes back at the next launch if this fails.
            if let status = try? await SparkAPI.shared.sendPurchase(purchase.jwsRepresentation) {
                await tx.finish()
                appState.pro = status
            } else {
                appState.errorBanner = "You're all paid up, but Flint couldn't be reached. Pro turns on the next time you open the app."
            }
            dismiss()
        }
        #if os(macOS)
        .frame(width: 460, height: 620)
        #endif
    }
}

/// The row in Profile and under a brainstorm: what Pro is, or that you have it. Only for someone signed in.
struct FlintProSection: View {
    var appState: AppState
    @State private var showingPlans = false

    var body: some View {
        if appState.isLoggedIn, let pro = appState.pro {
            Section {
                if pro.isPro {
                    Label("You have Flint Pro", systemImage: "checkmark.seal.fill")
                } else {
                    Button("Get Flint Pro") { showingPlans = true }
                        .accessibilityIdentifier("getPro")
                        .sheet(isPresented: $showingPlans) { FlintProView(appState: appState) }   // on the button: on the Section it closes itself
                }
            } footer: {
                Text(pro.source == "early" ? "You joined before Pro existed, so you have all of it for free." : FlintPro.words)
            }
        }
    }
}
