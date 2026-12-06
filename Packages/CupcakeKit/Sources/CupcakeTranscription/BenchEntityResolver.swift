import Foundation

public enum BenchEntityResolver {
    public static func bestReagentMatch(
        query: String,
        candidates: [BenchReagentCandidate],
        minimumScore: Double = 0.45
    ) -> BenchReagentCandidate? {
        let normalizedQuery = normalize(query)
        guard !normalizedQuery.isEmpty else { return nil }
        var bestCandidate: BenchReagentCandidate?
        var bestScore = 0.0
        for candidate in candidates {
            let score = similarity(query: normalizedQuery, target: normalize(candidate.name))
            if score > bestScore {
                bestScore = score
                bestCandidate = candidate
            }
        }
        return bestScore >= minimumScore ? bestCandidate : nil
    }

    public static func bestColumnMatch(
        query: String,
        candidates: [BenchMetadataColumnCandidate],
        minimumScore: Double = 0.45
    ) -> BenchMetadataColumnCandidate? {
        let normalizedQuery = normalize(query)
        guard !normalizedQuery.isEmpty else { return nil }
        var bestCandidate: BenchMetadataColumnCandidate?
        var bestScore = 0.0
        for candidate in candidates {
            let strippedName = stripSDRFWrapper(candidate.name)
            let names = [candidate.displayName, candidate.name, strippedName].compactMap { $0 }
            let score = names.map { similarity(query: normalizedQuery, target: normalize($0)) }.max() ?? 0
            if score > bestScore {
                bestScore = score
                bestCandidate = candidate
            }
        }
        return bestScore >= minimumScore ? bestCandidate : nil
    }

    public static func resolveMetadataValue(
        query: String,
        columnName: String,
        favourites: [BenchFavouriteCandidate],
        ontologyCandidates: [BenchOntologyCandidate]
    ) -> (value: String, sourceLabel: String) {
        let normalizedQuery = normalize(query)
        let columnFavourites = favourites.filter { $0.columnName.caseInsensitiveCompare(columnName) == .orderedSame }

        var bestFav: BenchFavouriteCandidate?
        var bestFavScore = 0.0
        for fav in columnFavourites {
            let labels = [fav.displayValue, fav.value].compactMap { $0 }
            let score = labels.map { similarity(query: normalizedQuery, target: normalize($0)) }.max() ?? 0
            if score > bestFavScore {
                bestFavScore = score
                bestFav = fav
            }
        }
        if let bestFav, bestFavScore >= 0.72 {
            return (bestFav.value, "favourite")
        }

        var bestOntology: BenchOntologyCandidate?
        var bestOntologyScore = 0.0
        for term in ontologyCandidates {
            let score = similarity(query: normalizedQuery, target: normalize(term.displayName))
            if score > bestOntologyScore {
                bestOntologyScore = score
                bestOntology = term
            }
        }
        if let bestOntology, bestOntologyScore >= 0.65 {
            return (bestOntology.formattedValue, "ontology")
        }

        return (query.trimmingCharacters(in: .whitespacesAndNewlines), "literal")
    }

    public static func calculateMolarityMass(
        concentration: Double,
        concentrationUnit: String,
        volume: Double,
        volumeUnit: String,
        molecularWeight: Double,
        reagentName: String? = nil
    ) -> BenchMolarityCalculationResult? {
        guard concentration > 0, volume > 0, molecularWeight > 0 else { return nil }
        guard let molarFactor = molarityFactorToMolar(concentrationUnit),
              let volumeFactor = volumeFactorToLiters(volumeUnit) else {
            return nil
        }
        let moles = (concentration * molarFactor) * (volume * volumeFactor)
        let grams = moles * molecularWeight
        let (displayValue, displayUnit): (Double, String)
        if grams >= 1.0 {
            (displayValue, displayUnit) = (grams, "g")
        } else if grams >= 1e-3 {
            (displayValue, displayUnit) = (grams * 1e3, "mg")
        } else if grams >= 1e-6 {
            (displayValue, displayUnit) = (grams * 1e6, "µg")
        } else {
            (displayValue, displayUnit) = (grams * 1e9, "ng")
        }
        let formatted = formatNumber(displayValue)
        let reagentSuffix = reagentName.map { " of \($0)" } ?? ""
        let spokenUnit: String
        switch displayUnit {
        case "g": spokenUnit = "grams"
        case "mg": spokenUnit = "milligrams"
        case "µg": spokenUnit = "micrograms"
        default: spokenUnit = "nanograms"
        }
        let spoken = "Weigh \(formatted) \(spokenUnit)\(reagentSuffix)."
        return BenchMolarityCalculationResult(
            massGrams: grams,
            displayValue: displayValue,
            displayUnit: displayUnit,
            spokenSummary: spoken
        )
    }

    private static func molarityFactorToMolar(_ unit: String) -> Double? {
        switch unit {
        case "M": return 1.0
        case "mM": return 1e-3
        case "µM": return 1e-6
        case "nM": return 1e-9
        default: return nil
        }
    }

    private static func volumeFactorToLiters(_ unit: String) -> Double? {
        switch unit {
        case "L": return 1.0
        case "mL": return 1e-3
        case "µL": return 1e-6
        case "nL": return 1e-9
        default: return nil
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.005 {
            return String(format: "%.0f", value)
        }
        if value >= 10 {
            return String(format: "%.1f", value)
        }
        return String(format: "%.2f", value)
    }

    public static func stripSDRFWrapper(_ columnName: String) -> String {
        guard let open = columnName.firstIndex(of: "["),
              let close = columnName.lastIndex(of: "]"),
              open < close else {
            return columnName
        }
        return String(columnName[columnName.index(after: open)..<close])
    }

    public static func normalize(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func similarity(query: String, target: String) -> Double {
        guard !query.isEmpty, !target.isEmpty else { return 0 }
        if query == target { return 1.0 }
        if target.hasPrefix(query) { return 0.92 }
        if target.contains(query) { return 0.85 }
        let queryTokens = Set(query.split(separator: " ").map(String.init))
        let targetTokens = Set(target.split(separator: " ").map(String.init))
        if !queryTokens.isEmpty && queryTokens.isSubset(of: targetTokens) {
            return 0.82
        }
        let overlap = Double(queryTokens.intersection(targetTokens).count)
        let union = Double(queryTokens.union(targetTokens).count)
        let jaccard = union > 0 ? overlap / union : 0
        let lev = normalizedLevenshtein(query, target)
        return max(jaccard * 0.9, lev)
    }

    private static func normalizedLevenshtein(_ lhs: String, _ rhs: String) -> Double {
        let a = Array(lhs)
        let b = Array(rhs)
        let maxLen = max(a.count, b.count)
        guard maxLen > 0 else { return 1.0 }
        var previous = Array(0...b.count)
        var current = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
            }
            swap(&previous, &current)
        }
        return max(0, 1.0 - Double(previous[b.count]) / Double(maxLen))
    }
}
