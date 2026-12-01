import Foundation

extension DS {
    /// Russian-locale formatters so numbers and dates look the same everywhere.
    enum Format {
        static let locale = Locale(identifier: "ru_RU")

        /// "0 МБ", "840 КБ", "4,2 МБ", "128 МБ", "1,3 ГБ".
        static func bytes(_ bytes: Int64) -> String {
            let value = Double(max(0, bytes))
            switch value {
            case 0:
                return "0 МБ"
            case ..<1_000_000:
                return "\(number(value / 1_000, digits: 0)) КБ"
            case ..<1_000_000_000:
                let mb = value / 1_000_000
                return "\(number(mb, digits: mb < 10 ? 1 : 0)) МБ"
            default:
                let gb = value / 1_000_000_000
                return "\(number(gb, digits: gb < 10 ? 1 : 0)) ГБ"
            }
        }

        /// "14 мая 2023".
        static func date(_ date: Date) -> String {
            dateFormatter.string(from: date)
        }

        /// Standalone month name, 1-based: monthName(11) → "Ноябрь".
        static func monthName(_ month: Int) -> String {
            let names = dateFormatter.standaloneMonthSymbols ?? []
            guard names.indices.contains(month - 1) else { return "" }
            let name = names[month - 1]
            return name.prefix(1).uppercased() + name.dropFirst()
        }

        /// "через 5 ч 12 мин", "через 40 мин", "меньше чем через минуту".
        static func countdown(to date: Date, from now: Date = .now) -> String {
            let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
            let (h, m) = (minutes / 60, minutes % 60)
            switch (h, m) {
            case (0, 0): return "меньше чем через минуту"
            case (0, _): return "через \(m) мин"
            case (_, 0): return "через \(h) ч"
            default: return "через \(h) ч \(m) мин"
            }
        }

        /// "0:42", "12:05", "1:02:03".
        static func duration(_ seconds: TimeInterval) -> String {
            let total = max(0, Int(seconds.rounded()))
            let (h, m, s) = (total / 3600, total % 3600 / 60, total % 60)
            return h > 0
                ? String(format: "%d:%02d:%02d", h, m, s)
                : String(format: "%d:%02d", m, s)
        }

        /// Video resolution by its short side: "4K", "1080p", "720p".
        static func resolution(shortSide: Double) -> String {
            switch shortSide {
            case 2000...: "4K"
            case 1400...: "1440p"
            default: "\(Int(shortSide.rounded()))p"
            }
        }

        /// "24 Мп", "8,1 Мп", "0,8 Мп".
        static func megapixels(_ value: Double) -> String {
            let digits = value < 10 && abs(value - value.rounded()) > 0.05 ? 1 : 0
            return "\(number(value, digits: digits)) Мп"
        }

        /// "−46%".
        static func reduction(_ share: Double) -> String {
            "−\(Int((share * 100).rounded()))%"
        }

        /// Russian plural form: plural(3, "копия", "копии", "копий") → "копии".
        static func plural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
            let (mod10, mod100) = (count % 10, count % 100)
            if mod10 == 1 && mod100 != 11 { return one }
            if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
            return many
        }

        private static func number(_ value: Double, digits: Int) -> String {
            value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        }

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.dateFormat = "d MMMM yyyy"
            return formatter
        }()
    }
}
