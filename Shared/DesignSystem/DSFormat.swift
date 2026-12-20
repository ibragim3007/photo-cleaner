import Foundation

extension DS {
    /// Formatters that follow the app's language, so numbers and dates look the same everywhere.
    enum Format {
        /// The language the app is running in, with the user's region.
        static var locale: Locale { .autoupdatingCurrent }

        /// "0 MB", "840 KB", "4.2 MB", "128 MB", "1.3 GB".
        /// A counted phrase without its number — «свайпов» from «25 свайпов» — for words set
        /// beside a big number. The catalog needs the number in every plural form, so it's dropped here.
        static func unitWord(_ phrase: String) -> String {
            String(phrase.drop { !$0.isLetter })
        }

        static func bytes(_ bytes: Int64) -> String {
            let value = Double(max(0, bytes))
            switch value {
            case 0:
                return String(localized: "\(number(0, digits: 0)) MB", comment: "File size in megabytes")
            case ..<1_000_000:
                return String(localized: "\(number(value / 1_000, digits: 0)) KB", comment: "File size in kilobytes")
            case ..<1_000_000_000:
                let mb = value / 1_000_000
                return String(localized: "\(number(mb, digits: mb < 10 ? 1 : 0)) MB", comment: "File size in megabytes")
            default:
                let gb = value / 1_000_000_000
                return String(localized: "\(number(gb, digits: gb < 10 ? 1 : 0)) GB", comment: "File size in gigabytes")
            }
        }

        /// "May 14, 2023" / "14 мая 2023".
        static func date(_ date: Date) -> String {
            dateFormatter.string(from: date)
        }

        /// Standalone month name, 1-based: monthName(11) → "November".
        static func monthName(_ month: Int) -> String {
            let names = dateFormatter.standaloneMonthSymbols ?? []
            guard names.indices.contains(month - 1) else { return "" }
            let name = names[month - 1]
            return name.prefix(1).uppercased() + name.dropFirst()
        }

        /// "in 5h 12m", "in 40 min", "in less than a minute".
        static func countdown(to date: Date, from now: Date = .now) -> String {
            let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
            let (h, m) = (minutes / 60, minutes % 60)
            switch (h, m) {
            case (0, 0): return String(localized: "in less than a minute")
            case (0, _): return String(localized: "in \(m) min", comment: "Countdown, minutes only")
            case (_, 0): return String(localized: "in \(h) h", comment: "Countdown, hours only")
            default: return String(localized: "in \(h) h \(m) min", comment: "Countdown, hours and minutes")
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

        /// "24 MP", "8.1 MP", "0.8 MP".
        static func megapixels(_ value: Double) -> String {
            let digits = value < 10 && abs(value - value.rounded()) > 0.05 ? 1 : 0
            return String(localized: "\(number(value, digits: digits)) MP", comment: "Camera megapixels")
        }

        /// "−46%".
        static func reduction(_ share: Double) -> String {
            "−\(Int((share * 100).rounded()))%"
        }

        private static func number(_ value: Double, digits: Int) -> String {
            value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        }

        private static var dateFormatter: DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = locale
            if locale.language.languageCode == .russian {
                formatter.dateFormat = "d MMMM yyyy"
            } else {
                formatter.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
            }
            return formatter
        }
    }
}
