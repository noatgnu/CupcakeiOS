import CupcakeWatchShared
import SwiftUI

struct DurationFieldValues: Equatable {
    var days = ""
    var hours = ""
    var minutes = ""
    var seconds = ""

    init() {}

    init(totalSeconds: Int?) {
        guard let totalSeconds, totalSeconds > 0 else { return }
        let parts = CupcakeDurationParts(totalSeconds: totalSeconds)
        days = parts.days > 0 ? String(parts.days) : ""
        hours = parts.hours > 0 ? String(parts.hours) : ""
        minutes = parts.minutes > 0 ? String(parts.minutes) : ""
        seconds = parts.seconds > 0 ? String(parts.seconds) : ""
    }

    var isEmpty: Bool {
        [days, hours, minutes, seconds].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var isValid: Bool {
        [days, hours, minutes, seconds].allSatisfy { value in
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || Int(trimmed).map { $0 >= 0 } == true
        }
    }

    var totalSeconds: Int? {
        guard let resolvedSeconds, resolvedSeconds > 0 else { return nil }
        return resolvedSeconds
    }

    var resolvedSeconds: Int? {
        guard !isEmpty, isValid else { return nil }
        func value(_ text: String) -> Int { Int(text.trimmingCharacters(in: .whitespaces)) ?? 0 }
        let total = CupcakeDurationParts(
            days: value(days),
            hours: value(hours),
            minutes: value(minutes),
            seconds: value(seconds)
        ).totalSeconds
        return total
    }
}

struct DurationInputFields: View {
    @Binding var values: DurationFieldValues
    let minutesIdentifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                field("Days", unit: "d", text: $values.days, identifier: "\(minutesIdentifier)Days")
                field("Hours", unit: "h", text: $values.hours, identifier: "\(minutesIdentifier)Hours")
                field("Minutes", unit: "m", text: $values.minutes, identifier: minutesIdentifier)
                field("Seconds", unit: "s", text: $values.seconds, identifier: "\(minutesIdentifier)Seconds")
            }
            if let total = values.totalSeconds {
                Text(CupcakeDuration.compact(total))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(minutesIdentifier)Total")
            } else if !values.isValid {
                Text("Use whole numbers only.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func field(_ label: String, unit: String, text: Binding<String>, identifier: String) -> some View {
        HStack(spacing: 4) {
            TextField(label, text: text, prompt: Text("0"))
                .labelsHidden()
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
            Text(unit)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }
}
