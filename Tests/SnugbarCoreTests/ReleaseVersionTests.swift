import SnugbarCore
import Testing

struct ReleaseVersionTests {
    @Test func comparesNumbersAndNotText() throws {
        func version(_ text: String) throws -> ReleaseVersion { try #require(ReleaseVersion(text)) }
        #expect(try version("0.10.0") > version("0.9.9"))
        #expect(try version("v1.0") == version("1.0.0"))
        #expect(try version("1.0.1") > version("1.0"))
        #expect(try version("v2.0.1").description == "2.0.1")
    }

    @Test(arguments: [
        "", "v", "1.", ".1", "1..2", "1.0-beta", "-1", "1.2.3.4.5", "1234567", "١.٢", "1 0", "vv1",
    ])
    func refusesEverythingElse(_ text: String) { #expect(ReleaseVersion(text) == nil) }
}
