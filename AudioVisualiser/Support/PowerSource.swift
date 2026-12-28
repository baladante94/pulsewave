import Combine
import IOKit.ps

/// Whether the Mac is running on its battery, so the visuals can draw fewer frames there.
@MainActor
final class PowerSource: ObservableObject {
    static let shared = PowerSource()

    @Published private(set) var isOnBattery = PowerSource.readsBattery()

    private init() {
        let source = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { PowerSource.shared.refresh() }
        }, nil)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source.takeRetainedValue(), .commonModes) }
    }

    // Charging progress reports here too, so only a real change is published.
    private func refresh() {
        let now = Self.readsBattery()
        if now != isOnBattery { isOnBattery = now }
    }

    private static func readsBattery() -> Bool {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
    }
}
