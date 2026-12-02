//
//  DeviceActivityMonitorExtension.swift
//  DeviceActivityMonitor
//
//  El nombre de la clase debe coincidir con NSExtensionPrincipalClass del Info.plist.
//
 
import Foundation
import DeviceActivity
 
class DeviceActivityMonitorExtension: DeviceActivityMonitor {
 
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        BlockEngine.reevaluate()
    }
 
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        BlockEngine.reevaluate()
    }
 
    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)
 
        if event == .dailyLimit {
            StorageManager.shared.markDailyLimitReached(dayKey: BlockTime.dayKey(for: Date()))
        }
        BlockEngine.reevaluate()
    }
}
