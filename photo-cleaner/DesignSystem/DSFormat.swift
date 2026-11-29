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
