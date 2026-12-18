import AppKit

// Inspect only the launch metadata supplied by AppKit while it is available.
// No event handlers, remote commands or custom launch arguments.
enum LaunchIntent {
    case quiet, manual

    static func classify(_ event: NSAppleEventDescriptor?, reopen: Bool) -> LaunchIntent {
        guard let event, event.eventClass == kCoreEventClass,
              event.eventID == (reopen ? kAEReopenApplication : kAEOpenApplication)
        else { return .quiet }
        func field(_ key: AEKeyword) -> NSAppleEventDescriptor? {
            event.paramDescriptor(forKeyword:key) ?? event.attributeDescriptor(forKeyword:key)
        }
        let property = field(keyAEPropData)
        for marker in [keyAELaunchedAsLogInItem,keyAELaunchedAsServiceItem] {
            if property?.enumCodeValue == marker || field(marker) != nil ||
                (property?.isRecordDescriptor == true && property?.paramDescriptor(forKeyword:marker) != nil) { return .quiet }
        }
        if let restore = field(keyAERestoreAppState),
           restore.enumCodeValue != kAENo && (restore.descriptorType != typeBoolean || restore.booleanValue) {
            return .quiet
        }
        // 'aapd' is the optional activation hint on newer macOS reopen events.
        if let activation = field(0x61617064), !activation.booleanValue { return .quiet }
        return .manual
    }
}
