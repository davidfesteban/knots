import Foundation

@main enum BridgeFixture {
    @MainActor static func main() async throws {
        let session = LocalMCP()
        session.start("# Test\n\nLocal text")
        defer { session.stop() }
        for _ in 0..<80 where session.address == nil && session.error == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let address = session.address else { throw NSError(domain: "Test listener", code: 1) }
        // stdout is an anonymous pipe to the test client.
        FileHandle.standardOutput.write(
            try JSONEncoder().encode(["address": address, "token": session.token]) + Data([10]))
        for _ in 0..<300 where session.proposal == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(session.proposal == "# Test\n\nNew text")
        try await Task.sleep(for: .milliseconds(500))
        session.stop()
        precondition(session.address == nil && session.token.isEmpty && session.proposal == nil)
    }
}
