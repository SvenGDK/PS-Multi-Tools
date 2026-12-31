import Foundation

/// An error of the system: a file or a connection failed.
class IOException: Error, CustomStringConvertible, @unchecked Sendable {
    let message: String
    let cause: Error?

    init(_ message: String = "", cause: Error? = nil) {
        self.message = message
        self.cause = cause
    }

    var description: String { "\(type(of: self)): \(message)" }

    /// The error of the last call of the system.
    static func system(_ code: Int32 = errno, _ path: String = "") -> IOException {
        let text = String(cString: strerror(code)) + (path.isEmpty ? "" : ": \(path)")
        switch code {
        case ENOENT, ENOTDIR: return FileNotFoundException(path.isEmpty ? text : path)
        case EACCES, EPERM, EROFS: return AccessException(text)
        case ENOSPC, EDQUOT: return DiskFullException(text)
        case ETIMEDOUT, EAGAIN: return SocketTimeoutException(text)
        case ECONNREFUSED, EHOSTUNREACH, ENETUNREACH, EHOSTDOWN, ENETDOWN: return ConnectException(text)
        case ECONNRESET, EPIPE, ENOTCONN, ECONNABORTED, EBADF: return SocketException(text)
        default: return IOException(text)
        }
    }
}

/// The data ends before it is complete.
final class EOFException: IOException, @unchecked Sendable {}

final class FileNotFoundException: IOException, @unchecked Sendable {}

/// The system does not allow the access.
final class AccessException: IOException, @unchecked Sendable {}

final class DiskFullException: IOException, @unchecked Sendable {}

class SocketException: IOException, @unchecked Sendable {}

/// Nobody answers at the address, or the service is not running.
final class ConnectException: SocketException, @unchecked Sendable {}

final class SocketTimeoutException: IOException, @unchecked Sendable {}

/// The name of a server cannot be found, or its certificate is not valid.
final class ServerException: IOException, @unchecked Sendable {}

/// The server answered with an error code.
final class HttpStatusException: IOException, @unchecked Sendable {
    let status: Int

    init(_ status: Int) {
        self.status = status
        super.init("HTTP \(status)")
    }
}

/// The job was cancelled.
struct CancellationException: Error {}

/// An error whose message is written for the user and can be shown as it is.
class UserException: Error, CustomStringConvertible, @unchecked Sendable {
    let message: String
    let cause: Error?

    init(_ message: String, cause: Error? = nil) {
        self.message = message
        self.cause = cause
    }

    var description: String { message }
}

/// The data of a file does not fit its format. The message is written for the user.
final class FormatException: UserException, @unchecked Sendable {}

/// Text for the user: the own message of a ``UserException``, a readable text for common errors of the system.
func describe(_ error: Error) -> String {
    switch error {
    case let error as UserException: return error.message
    case let error as HttpStatusException: return t("The server answered with error {0}.", error.status)
    case is FileNotFoundException: return t("A file does not exist.")
    case is EOFException: return t("The file ends too early. It is damaged or incomplete.")
    case is AccessException: return t("Access denied. Check the write protection and your permissions for this file or folder.")
    case is DiskFullException: return t("The drive is full.")
    case is ServerException: return t("The server cannot be reached. Check the internet connection.")
    case is SocketTimeoutException: return t("No answer in time.")
    case is SocketException: return t("No connection. Check the IP address, the port and that the service is running.")
    case let error as IOException: return error.message.isEmpty ? String(describing: type(of: error)) : error.message
    case is CancellationException: return t("Canceled.")
    default: return describeFoundation(error as NSError)
    }
}

/// Errors of the frameworks of Apple.
private func describeFoundation(_ error: NSError) -> String {
    if error.domain == NSPOSIXErrorDomain { return describe(IOException.system(Int32(error.code))) }
    if error.domain == NSURLErrorDomain { return describe(webError(error)) }
    if error.domain == NSCocoaErrorDomain {
        switch error.code {
        case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return t("A file does not exist.")
        case NSFileReadNoPermissionError, NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError: return describe(AccessException())
        case NSFileWriteOutOfSpaceError: return t("The drive is full.")
        default: break
        }
    }
    return error.localizedDescription
}

/// An error of URLSession in the form that the rest of the app knows.
func webError(_ error: Error) -> IOException {
    let error = error as NSError
    switch error.code {
    case NSURLErrorTimedOut: return SocketTimeoutException(error.localizedDescription, cause: error)
    case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost: return ConnectException(error.localizedDescription, cause: error)
    case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff,
         NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateUntrusted,
         NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid:
        return ServerException(error.localizedDescription, cause: error)
    default: return IOException(error.localizedDescription, cause: error)
    }
}

/// Runs a block whose failure does not matter, such as closing something that is broken already.
func quietly(_ block: () throws -> Void) {
    do { try block() } catch {}
}
