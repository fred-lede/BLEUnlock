import AppKit
import XCTest
@testable import BLEUnlock

final class UnlockGateTests: XCTestCase {
    func testStartMonitorDoesNotMarkDevicePresent() {
        let ble = BLE()

        ble.startMonitor(uuid: UUID())

        XCTAssertFalse(ble.presence)
    }

    func testSystemSleepInvalidatesPresenceAndWakeNeedsFreshObservation() {
        let app = AppDelegate()
        app.ble.presence = true
        addTeardownBlock {
            NSApp.setActivationPolicy(.accessory)
        }

        app.onSystemSleep()

        XCTAssertFalse(app.ble.presence)
        XCTAssertTrue(app.systemSleep)

        // Simulate the delayed system-wake job, which only clears systemSleep.
        app.systemSleep = false
        XCTAssertFalse(app.canUnlockScreen())

        // A fresh proximity confirmation is required to reopen the gate.
        app.ble.presence = true
        XCTAssertTrue(app.canUnlockScreen())
    }

    func testDisplaySleepInvalidatesPresence() {
        let app = AppDelegate()
        app.ble.presence = true

        app.onDisplaySleep()

        XCTAssertFalse(app.ble.presence)
        XCTAssertTrue(app.displaySleep)
    }

    func testAwayDoesNotClearManualLock() {
        let app = AppDelegate()
        app.ble.lockRSSI = app.ble.LOCK_DISABLED
        app.manualLock = true

        app.updatePresence(presence: false, reason: "away")

        XCTAssertTrue(app.manualLock)
    }

    func testVerifiedUnlockClearsManualLock() {
        let app = AppDelegate()
        app.ble.unlockRSSI = app.ble.UNLOCK_DISABLED
        app.manualLock = true

        app.onUnlock()
        XCTAssertFalse(app.manualLock)

        // Let onUnlock's scheduled timers fire inside this test.
        let drained = expectation(description: "scheduled timers fired")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            drained.fulfill()
        }
        wait(for: [drained], timeout: 5)
    }

    func testConfirmationAfterSleepInvalidationDoesNotWakeDisplay() {
        let app = AppDelegate()
        let originalWakeOnProximity = UserDefaults.standard.bool(forKey: "wakeOnProximity")
        UserDefaults.standard.set(true, forKey: "wakeOnProximity")
        addTeardownBlock {
            UserDefaults.standard.set(originalWakeOnProximity, forKey: "wakeOnProximity")
        }
        app.ble.presence = true

        app.onDisplaySleep()

        XCTAssertTrue(app.presenceInvalidatedBySleep)
        XCTAssertFalse(app.canWakeDisplayOnPresence())

        // The first confirmation after sleep-induced invalidation must not wake.
        app.updatePresence(presence: true, reason: "close")

        XCTAssertFalse(app.presenceInvalidatedBySleep)
        XCTAssertNil(app.wakeTimer)
    }

    func testGenuineAwayThenNearConfirmationStillWakesDisplay() {
        let app = AppDelegate()
        let originalWakeOnProximity = UserDefaults.standard.bool(forKey: "wakeOnProximity")
        UserDefaults.standard.set(true, forKey: "wakeOnProximity")
        addTeardownBlock {
            UserDefaults.standard.set(originalWakeOnProximity, forKey: "wakeOnProximity")
        }
        app.ble.lockRSSI = app.ble.LOCK_DISABLED
        // Device nearby at sleep time: the first confirmation is the
        // oscillation case that must be suppressed.
        app.ble.presence = true

        app.onDisplaySleep()
        // The first confirmation after sleep-induced invalidation is consumed without waking.
        app.updatePresence(presence: true, reason: "close")

        // A genuine away->near cycle reopens the decision. wakeDisplay() is a C
        // function with real display side effects, so the extracted gate is the
        // headless seam: with the flag consumed it is open again, and the next
        // confirmation takes the wake branch.
        app.updatePresence(presence: false, reason: "away")

        XCTAssertTrue(app.canWakeDisplayOnPresence())
    }

    func testAwayAtSleepDoesNotSuppressReturnWake() {
        let app = AppDelegate()
        let originalWakeOnProximity = UserDefaults.standard.bool(forKey: "wakeOnProximity")
        UserDefaults.standard.set(true, forKey: "wakeOnProximity")
        addTeardownBlock {
            UserDefaults.standard.set(originalWakeOnProximity, forKey: "wakeOnProximity")
        }
        // Device already away when the display sleeps: the sleep-induced
        // invalidation must not eat the genuine away->return wake.
        app.ble.presence = false

        app.onDisplaySleep()

        XCTAssertFalse(app.presenceInvalidatedBySleep)
        XCTAssertTrue(app.canWakeDisplayOnPresence())
        // Gate open: the next fresh confirmation (device return) takes the
        // wake branch. wakeDisplay() is a C function with real display side
        // effects, so the extracted gate is the headless seam.
    }
}