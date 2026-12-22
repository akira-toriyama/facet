import Testing
@testable import FacetCore

/// The process logger is sill LogKit's family default for facet: the file
/// every facet doc, script and capsule profile names.
@Suite struct LoggingTests {
    @Test func processLoggerWritesTheFacetLog() {
        #expect(log.path == "/tmp/facet.log")
    }
}
