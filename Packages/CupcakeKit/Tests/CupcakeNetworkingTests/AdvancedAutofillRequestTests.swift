import Foundation
import Testing

@testable import CupcakeNetworking

@Suite("AdvancedAutofillRequest")
struct AdvancedAutofillRequestTests {
    @Test("sends the snake_case keys the server reads")
    func snakeCaseKeys() throws {
        let request = AdvancedAutofillRequest(
            templateSamples: [1, 2],
            targetSampleCount: 12,
            variations: [
                .range(columnId: 7, start: 1, end: 4, step: 1),
                .list(columnId: 8, values: ["TMT126", "TMT127N", "TMT127C"]),
                .pattern(columnId: 9, pattern: "F{i}", count: 3),
            ],
            fillStrategy: .interleaved
        )
        let data = try JSONSerialization.data(withJSONObject: request.rawJSON)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(json.keys) == ["template_samples", "target_sample_count", "fill_strategy", "variations"])
        #expect(json["template_samples"] as? [Int] == [1, 2])
        #expect(json["target_sample_count"] as? Int == 12)
        #expect(json["fill_strategy"] as? String == "interleaved")
        let variations = try #require(json["variations"] as? [[String: Any]])
        #expect(variations.map { $0["column_id"] as? Int64 } == [7, 8, 9])
        #expect(variations.allSatisfy { $0["columnId"] == nil })
        #expect(variations[0]["end"] as? Int == 4)
        #expect(variations[1]["values"] as? [String] == ["TMT126", "TMT127N", "TMT127C"])
        #expect(variations[2]["pattern"] as? String == "F{i}")
    }
}
