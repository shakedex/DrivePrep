import DiskArbitration
import Foundation

/// Tells when a disk is plugged in, pulled, mounted or renamed. Watches only.
public final class DriveWatcher: @unchecked Sendable {
    private let session: DASession?
    private let onChange: @Sendable () -> Void

    public init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        session = DASessionCreate(kCFAllocatorDefault)
        guard let session else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, { _, context in DriveWatcher.fire(context) }, context)
        DARegisterDiskDisappearedCallback(session, nil, { _, context in DriveWatcher.fire(context) }, context)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, { _, _, context in DriveWatcher.fire(context) }, context)
        DASessionSetDispatchQueue(session, DispatchQueue.main)
    }

    deinit {
        if let session { DASessionSetDispatchQueue(session, nil) }
    }

    private static func fire(_ context: UnsafeMutableRawPointer?) {
        guard let context else { return }
        Unmanaged<DriveWatcher>.fromOpaque(context).takeUnretainedValue().onChange()
    }
}
