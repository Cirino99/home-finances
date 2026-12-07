import Foundation
import Testing
@testable import AppSecurity

struct PINHasherTests {
    /// Vettore di prova di PBKDF2-HMAC-SHA256 (RFC 7914 § 11), primi 32 byte.
    @Test func matchesReferenceVector() throws {
        let hash = try PINHasher.derive(pin: "passwd", salt: Data("salt".utf8), iterations: 1)
        #expect(hash == Data(hex: "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc"))
    }

    /// Due salt casuali danno due derivazioni diverse dallo stesso PIN.
    @Test func randomSaltsGiveDifferentKeys() throws {
        let first = try PINHasher.randomBytes(count: PINHasher.saltLength)
        let second = try PINHasher.randomBytes(count: PINHasher.saltLength)
        #expect(first != second)
        let firstKey = try PINHasher.derive(pin: "123456", salt: first, iterations: 1)
        #expect(firstKey.count == PINHasher.hashLength)
        #expect(firstKey != (try PINHasher.derive(pin: "123456", salt: second, iterations: 1)))
    }

    @Test func defaultIterationsMeetSpecification() {
        #expect(PasscodeService.defaultIterations >= 600_000)
    }

}
