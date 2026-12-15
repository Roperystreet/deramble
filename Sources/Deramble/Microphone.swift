import AVFoundation
import CoreAudio
import IOKit

/// Chooses which microphone to record from.
enum Microphone {
    static var all: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
    }

    /// The microphone the user picked if it is connected, otherwise the best one available.
    static func device(preferredID: String?) -> AVCaptureDevice? {
        let devices = all
        if let preferredID, let preferred = devices.first(where: { $0.uniqueID == preferredID }) { return preferred }
        let systemDefault = AVCaptureDevice.default(for: .audio)
        guard let systemDefault, isWireless(systemDefault) else { return systemDefault ?? devices.first }
        // Wireless microphones take a second or more to wake up and cut off the first words.
        // Bluetooth headphones also drop to call quality while their microphone is on.
        let builtIn = devices.first { $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) }
        return isLidClosed ? systemDefault : builtIn ?? systemDefault
    }

    private static func isWireless(_ device: AVCaptureDevice) -> Bool {
        [
            kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
            kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless,
        ].contains(UInt32(bitPattern: device.transportType))
    }

    /// The built-in microphone is switched off while a MacBook's lid is closed.
    private static var isLidClosed: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let state = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, nil, 0)
        return state?.takeRetainedValue() as? Bool ?? false
    }
}
