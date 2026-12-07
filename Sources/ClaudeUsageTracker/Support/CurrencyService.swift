import Foundation

/// Formats USD amounts, optionally converted to EUR with a daily-cached exchange rate.
@MainActor
final class CurrencyService: ObservableObject {
    private static let rateKey = "lastExchangeRate"
    private static let dateKey = "lastExchangeRateUpdate"
    private static let fallbackRate = 0.92

    @Published private(set) var eurRate: Double
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        eurRate = defaults.object(forKey: Self.rateKey) as? Double ?? Self.fallbackRate
    }

    func refreshIfNeeded() async {
        if let last = defaults.object(forKey: Self.dateKey) as? Date, Date().timeIntervalSince(last) < 86_400 { return }
        var rate = await Self.fetchEURRate(from: "https://open.er-api.com/v6/latest/USD", timeout: 60)
        if rate == nil {
            // Same JSON shape; only asked when the first source fails.
            rate = await Self.fetchEURRate(from: "https://allratestoday.com/api/open/latest/USD", timeout: 15)
        }
        guard let eur = rate else { return }
        eurRate = eur
        defaults.set(eur, forKey: Self.rateKey)
        defaults.set(Date(), forKey: Self.dateKey)
    }

    private nonisolated static func fetchEURRate(from source: String, timeout: TimeInterval) async -> Double? {
        guard let url = URL(string: source),
              let result = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: timeout)),
              let json = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
              let rates = json["rates"] as? [String: Double],
              let eur = rates["EUR"] else { return nil }
        return eur
    }

    func format(_ usd: Double, currency: DisplayCurrency, language: AppLanguage) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = language.locale
        formatter.currencyCode = currency.rawValue
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let value = currency == .eur ? usd * eurRate : usd
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    /// Per-million prices: 2 decimals, up to 4 only for sub-10-cent prices (e.g. embeddings) so they don't show as 0,00.
    func formatPrice(_ usd: Double, currency: DisplayCurrency, language: AppLanguage) -> String {
        let value = currency == .eur ? usd * eurRate : usd
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = language.locale
        formatter.currencyCode = currency.rawValue
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = abs(value) < 0.1 ? 4 : 2
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.4f", value)
    }
}
