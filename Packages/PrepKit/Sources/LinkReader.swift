import Foundation
import IOKit

/// Finds out how a disk is attached. Reads only.
public protocol LinkReader: Sendable {
    func link(forDisk id: String) -> Link?
}

/// Walks up from the disk in the I/O registry to the USB device or Thunderbolt tunnel it hangs off.
public struct IOKitLinkReader: LinkReader {
    public init() {}

    public func link(forDisk id: String) -> Link? {
        guard let matching = IOBSDNameMatching(kIOMainPortDefault, 0, id) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        func ancestor(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(
                service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        let speed = (ancestor("UsbLinkSpeed") as? NSNumber)?.int64Value
        let product = (ancestor("USB Product Name") as? String) ?? (ancestor("kUSBProductString") as? String)
        let tunnelled = (ancestor("IOPCITunnelled") as? Bool) ?? false
        let serial = ((ancestor("USB Serial Number") as? String) ?? (ancestor("kUSBSerialNumberString") as? String)
            ?? (ancestor("Serial Number") as? String))?.trimmingCharacters(in: .whitespaces)
        if speed == nil, !tunnelled, serial == nil { return nil }
        return Link(usbBitsPerSecond: speed, thunderbolt: speed == nil && tunnelled, product: product,
                    serial: serial?.isEmpty == false ? serial : nil)
    }
}
