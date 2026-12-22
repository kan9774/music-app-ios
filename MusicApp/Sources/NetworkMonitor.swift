import Foundation
import Network

/// Estado actual de la conexión de red del dispositivo.
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published private(set) var isConnected = true
    @Published private(set) var isWiFi = true
    @Published private(set) var isExpensive = false

    private var pathChangeHandlers: [() -> Void] = []
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.kan9774.musicappios.network-monitor")

    /// Agrega un observador; se invoca en el hilo principal cuando cambia la red.
    func addPathChangeHandler(_ handler: @escaping () -> Void) {
        pathChangeHandlers.append(handler)
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let wifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            let expensive = path.isExpensive
            DispatchQueue.main.async {
                guard let self = self else { return }
                let changed = self.isConnected != connected
                    || self.isWiFi != wifi
                    || self.isExpensive != expensive
                self.isConnected = connected
                self.isWiFi = wifi
                self.isExpensive = expensive
                if changed {
                    for handler in self.pathChangeHandlers {
                        handler()
                    }
                }
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
