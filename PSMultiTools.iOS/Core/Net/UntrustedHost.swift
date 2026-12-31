import Foundation
import Security

/// One server whose certificate the system does not trust, for example because it has expired. The user has to agree for exactly this server first.
/// After that the requests of its `client` get through, but only while it has the public key from the time of the question, so nobody can take its place.
/// All other servers, also after a redirection, are checked as usual.
final class UntrustedHost: @unchecked Sendable {
    /// Name of the server in lower case.
    let host: String
    /// SHA-256 value of the certificate, written like in a browser.
    let fingerprint: String
    /// For the requests that may talk to this server. It has its own connections, so the agreement is of no use for other requests.
    let client: WebClient

    init(host: String, certificate: SecCertificate) {
        let host = host.lowercased()
        let key = Self.keyOf(certificate)
        self.host = host
        fingerprint = sha256(Self.bytesOf(certificate)).toHex().chunked(2).joined(separator: ":")
        client = WebClient { name, trust in name.equalsIgnoreCase(host) && Self.certificateOf(trust).map(Self.keyOf) == key }
    }

    /// The certificate of the server itself.
    private static func certificateOf(_ trust: SecTrust) -> SecCertificate? { (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first }

    private static func bytesOf(_ certificate: SecCertificate) -> [UInt8] { [UInt8](SecCertificateCopyData(certificate) as Data) }

    /// The public key. The complete certificate stands in for a kind of key that the system does not know.
    private static func keyOf(_ certificate: SecCertificate) -> [UInt8] {
        guard let key = SecCertificateCopyKey(certificate), let data = SecKeyCopyExternalRepresentation(key, nil) else { return bytesOf(certificate) }
        return [UInt8](data as Data)
    }

    private static let certificateErrors = [
        NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid,
    ]

    /// True when a request failed because of the certificate of the server.
    static func isCertificateProblem(_ error: Error) -> Bool {
        var next: Error? = error
        for _ in 0..<10 {
            switch next {
            case let error as IOException: next = error.cause
            case let error as UserException: next = error.cause
            case let error?: return (error as NSError).domain == NSURLErrorDomain && certificateErrors.contains((error as NSError).code)
            case nil: return false
            }
        }
        return false
    }

    /// Looks which server of an address has a certificate that the system does not trust. The connection ends before anything is sent to this server.
    /// - Returns: nil when the certificates of all servers are fine. Other errors are passed on.
    static func find(_ url: String, operation: Operation? = nil) throws -> UntrustedHost? {
        let found = Atomic<UntrustedHost?>(nil)
        // This only remembers the certificate. The request fails all the same.
        let client = WebClient { host, trust in
            if !SecTrustEvaluateWithError(trust, nil), let certificate = certificateOf(trust) { found.value = UntrustedHost(host: host, certificate: certificate) }
            return false
        }
        do {
            try Web.open(url, operation: operation, client: client) { $0.setValue("bytes=0-0", forHTTPHeaderField: "Range") }.close()
            return nil
        } catch let error as IOException {
            try operation?.throwIfCancelled()
            guard let host = found.value else { throw error }
            return host
        }
    }
}
