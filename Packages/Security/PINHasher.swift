import CommonCrypto
import Foundation
import Security

/// PBKDF2-HMAC-SHA256 tramite CommonCrypto.
enum PINHasher {
    static let saltLength = 16
    static let hashLength = 32

    static func derive(pin: String, salt: Data, iterations: Int) throws -> Data {
        var derived = [UInt8](repeating: 0, count: hashLength)
        let status = salt.withUnsafeBytes { saltBuffer in
            derived.withUnsafeMutableBufferPointer { output in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pin, pin.utf8.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress, saltBuffer.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    output.baseAddress, output.count
                )
            }
        }
        guard status == Int32(kCCSuccess) else {
            throw PINHasherError.derivationFailed(status)
        }
        return Data(derived)
    }

    static func randomBytes(count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        guard status == errSecSuccess else {
            throw PINHasherError.randomGenerationFailed(status)
        }
        return Data(bytes)
    }
}

enum PINHasherError: Error {
    case derivationFailed(Int32)
    case randomGenerationFailed(OSStatus)
}
