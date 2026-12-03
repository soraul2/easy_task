import Foundation

/// Keep saved routines and existing tasks editable with the same minute values.
@available(watchOS 11, *)
public enum TaskEstimateRules {
    public enum Failure: LocalizedError, Equatable {
        case invalidMinutes

        public var errorDescription: String? {
            "예상 시간은 0 이상의 정수로 입력해 주세요."
        }
    }

    public static func isValid(_ minutes: Int?) -> Bool {
        minutes.map { $0 >= 0 } ?? true
    }

    public static func parse(_ text: String) throws -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        guard let minutes = Int(value), isValid(minutes) else { throw Failure.invalidMinutes }
        return minutes
    }

    /// A display total can overflow even though every stored estimate is valid.
    /// Return no total in that case, without changing any individual value.
    public static func totalMinutes(_ values: [Int]) -> Int? {
        var total = 0
        for value in values {
            guard isValid(value) else { return nil }
            let sum = total.addingReportingOverflow(value)
            guard !sum.overflow else { return nil }
            total = sum.partialValue
        }
        return total
    }
}
