import Foundation

/// Closed, flat wire format. UUIDs and verdicts need no escaping or delimiters.
/// Check raw members before decoding because JSONDecoder may collapse duplicates.
func validate(_ data: Data, for request: ModelRequest) throws -> ModelResponse {
    let invalid = ModelError.invalidResponse
    let whitespace = CharacterSet(charactersIn: " \t\r\n")
    guard data.count <= 4096,
          let json = String(data: data, encoding: .utf8)?.trimmingCharacters(in: whitespace),
          json.first == "{", json.last == "}", !json.contains("\\")
    else { throw invalid }

    var expected: Set<String> = [#""id""#, #""verdict""#, #""confidence""#, #""units""#]
    let members = json.dropFirst().dropLast().split(separator: ",", omittingEmptySubsequences: false)
    guard members.count == expected.count else { throw invalid }
    for member in members {
        let parts = member.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { throw invalid }
        let key = parts[0].trimmingCharacters(in: whitespace)
        guard expected.remove(key) != nil else { throw invalid }
        let value = parts[1].trimmingCharacters(in: whitespace)
        if key == #""units""#, value != "1" { throw invalid }
        if key == #""confidence""# {
            guard value.range(of: #"\A-?(0|[1-9][0-9]*)(\.[0-9]+)?([Ee][+-]?[0-9]+)?\z"#,
                              options: .regularExpression) != nil else { throw invalid }
        }
    }

    guard let response = try? JSONDecoder().decode(ModelResponse.self, from: data),
          response.id == request.id, response.units == 1,
          response.confidence.isFinite, (0...1).contains(response.confidence)
    else { throw invalid }
    switch (request.goal, response.verdict) {
    case (.describe, .described), (.detectChange, .changed), (.detectChange, .unchanged):
        return response
    default:
        throw invalid
    }
}
