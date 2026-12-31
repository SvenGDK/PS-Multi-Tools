extension Operation {
    /// Opens a connection to a console. Cancelling ends the attempt at once instead of after the whole waiting time.
    /// - Parameter prepare: Gets the socket before it connects.
    func connect(_ host: String, _ port: Int, timeout: Int = Connections.connectTime, prepare: (TcpSocket) throws -> Void = { _ in }) throws -> TcpSocket {
        let attempt = Atomic<TcpSocket?>(nil)
        return try watch(CloseAction { attempt.value?.close() }) { _ in
            try Connections.open(host, port, timeout: timeout) { socket in
                attempt.value = socket
                // The job can have been cancelled before there was something to close.
                try throwIfCancelled()
                try prepare(socket)
            }
        }
    }
}
