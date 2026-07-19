import SwiftUI
import StoreKit

/// Tip jar: three consumable tips, StoreKit 2. Every feature stays free —
/// this is purely a thank-you channel.
struct TipJarView: View {
    @State private var products: [Product] = []
    @State private var thanked = false
    @State private var loadFailed = false

    private static let productIDs = [
        "com.oneline.monkeyboard.tip.small",
        "com.oneline.monkeyboard.tip.medium",
        "com.oneline.monkeyboard.tip.large",
    ]

    var body: some View {
        List {
            Section {
                Text("MonKeyboard бүрэн үнэгүй. Хэрэв танд таалагдаж байвал жижиг талархал илгээж болно — заавал биш шүү!")
                    .font(.callout)
            }

            if thanked {
                Section {
                    Label("Маш их баярлалаа! 🧡", systemImage: "heart.fill")
                        .font(.headline)
                }
            }

            Section {
                if products.isEmpty {
                    Text(loadFailed ? "Одоогоор боломжгүй байна." : "Ачаалж байна…")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(products, id: \.id) { product in
                        Button {
                            Task { await purchase(product) }
                        } label: {
                            HStack {
                                Text(product.displayName)
                                Spacer()
                                Text(product.displayPrice)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Талархал")
        .task { await load() }
    }

    private func load() async {
        do {
            products = try await Product.products(for: Self.productIDs)
                .sorted { $0.price < $1.price }
        } catch {
            loadFailed = true
        }
    }

    private func purchase(_ product: Product) async {
        guard let result = try? await product.purchase() else { return }
        if case .success(let verification) = result,
           case .verified(let transaction) = verification {
            await transaction.finish()
            thanked = true
        }
    }
}
