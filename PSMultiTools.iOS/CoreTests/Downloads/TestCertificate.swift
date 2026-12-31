import Foundation
import Network
import Security
@testable import Core

/// A certificate that a test server signs itself. Each one gets a new key that only exists in the memory, so no secret is part of the source code, and the keychain
/// of the Mac stays as it is.
final class TestCertificate: @unchecked Sendable {
    let certificate: SecCertificate
    private let keys: SecKey

    /// - Parameter days: The time in which the certificate is valid, counted from today.
    init(_ name: String, days: ClosedRange<Int> = -1...1, keys: SecKey = newKeys()) {
        self.keys = keys
        let algorithm = Self.der(0x30, Self.der(0x06, Self.ecdsaWithSha256))
        let owner = Self.der(0x30, Self.der(0x31, Self.der(0x30, Self.der(0x06, Self.commonName), Self.der(0x0C, name.utf8Bytes))))
        let names = Self.der(0x30, Self.der(0x30, Self.der(0x06, Self.otherNames), Self.der(0x04, Self.der(0x30, Self.der(0x82, name.utf8Bytes)))))
        let content = Self.der(
            0x30, Self.der(0xA0, Self.der(0x02, [2])), Self.der(0x02, [1]), algorithm, owner, Self.der(0x30, Self.timeIn(days.lowerBound), Self.timeIn(days.upperBound)), owner, Self.publicPart(keys),
            Self.der(0xA3, names)
        )
        let signature = SecKeyCreateSignature(keys, .ecdsaSignatureMessageX962SHA256, Data(content) as CFData, nil)! as Data
        certificate = SecCertificateCreateWithData(nil, Data(Self.der(0x30, content, algorithm, Self.der(0x03, [0], [UInt8](signature)))) as CFData)!
    }

    var encoded: [UInt8] { [UInt8](SecCertificateCopyData(certificate) as Data) }

    /// The settings of a server that uses this certificate.
    func options() -> NWProtocolTLS.Options {
        let options = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(options.securityProtocolOptions, sec_identity_create(SecIdentityCreate(nil, certificate, keys)!)!)
        return options
    }

    static func newKeys() -> SecKey { SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256] as CFDictionary, nil)! }

    private static let ecdsaWithSha256: [UInt8] = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02]
    private static let commonName: [UInt8] = [0x55, 0x04, 0x03]
    private static let otherNames: [UInt8] = [0x55, 0x1D, 0x11]
    private static let ellipticKey: [UInt8] = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]
    private static let curve: [UInt8] = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]

    private static func publicPart(_ keys: SecKey) -> [UInt8] {
        let point = SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(keys)!, nil)! as Data
        return der(0x30, der(0x30, der(0x06, ellipticKey), der(0x06, curve)), der(0x03, [0], [UInt8](point)))
    }

    private static func timeIn(_ days: Int) -> [UInt8] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyyMMddHHmmss'Z'"
        return der(0x18, format.string(from: Date(timeIntervalSinceNow: Double(days) * 86_400)).utf8Bytes)
    }

    /// One element of the binary form of certificates: kind, length and content.
    private static func der(_ kind: UInt8, _ parts: [UInt8]...) -> [UInt8] {
        let content = parts.flatMap { $0 }
        let count = content.count
        let length: [UInt8] = count >= 256 ? [0x82, UInt8(count >> 8), UInt8(count & 255)] : count >= 128 ? [0x81, UInt8(count)] : [UInt8(count)]
        return [kind] + length + content
    }
}

/// Takes encrypted connections and passes their content on to a server without encryption.
final class EncryptedFront: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "EncryptedFront", attributes: .concurrent)

    init(_ certificate: TestCertificate, to port: Int) throws {
        let settings = NWParameters(tls: certificate.options())
        settings.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: settings)
        let isReady = CountDown()
        listener.stateUpdateHandler = { if $0 == .ready { isReady.countDown() } }
        listener.newConnectionHandler = { [queue] in Self.connect($0, port, queue) }
        listener.start(queue: queue)
        if !isReady.wait(milliseconds: 5000) { throw IOException("The encrypted server does not start.") }
    }

    var port: Int { Int(listener.port!.rawValue) }

    func close() { listener.cancel() }

    private static func connect(_ client: NWConnection, _ port: Int, _ queue: DispatchQueue) {
        client.stateUpdateHandler = { state in
            // Without a handshake there is nothing to pass on.
            guard case .ready = state, let server = try? Connections.open("127.0.0.1", port) else { return }
            pass(client, server)
            startThread("Encrypted answers") {
                var buffer = bytes(1 << 16)
                while let read = try? server.input.read(&buffer), read >= 0 {
                    let isSent = CountDown()
                    client.send(content: Data(buffer[0..<read]), completion: .contentProcessed { _ in isSent.countDown() })
                    isSent.wait()
                }
                client.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    queue.asyncAfter(deadline: .now() + 0.2) { client.cancel() }
                })
            }
        }
        client.start(queue: DispatchQueue(label: "EncryptedFront.connection"))
    }

    private static func pass(_ client: NWConnection, _ server: TcpSocket) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, error in
            if let data { quietly { try server.output.write([UInt8](data)) } }
            if isComplete || error != nil { quietly { try server.finishWriting() } } else { pass(client, server) }
        }
    }
}
