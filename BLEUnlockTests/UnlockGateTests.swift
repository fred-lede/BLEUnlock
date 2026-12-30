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

    func testDisplayWakeDoesNotStampUnlockTime() {
        let app = AppDelegate()
        app.unlockedAt = 12345

        app.onDisplayWake()

        // Display wake must not start the intrusion grace window: only a
        // verified automatic unlock stamps unlockedAt (tryUnlockScreen), so a
        // genuine manual unlock right after wake still alerts intruded.
        XCTAssertEqual(app.unlockedAt, 12345)
        XCTAssertFalse(app.displaySleep)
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
        // A trusted local source (lockNow, the lock-state poll, ...) observed
        // the screen locked earlier this session, so the notification is
        // verified.
        app.sawScreenLock = true
        // Keep the scheduled checkUpdate from hitting the network in tests.
        let originalLastUpdateCheck = UserDefaults.standard.double(forKey: "lastUpdateCheck")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
        addTeardownBlock {
            UserDefaults.standard.set(originalLastUpdateCheck, forKey: "lastUpdateCheck")
        }

        app.onUnlock()
        XCTAssertFalse(app.manualLock)
        // The verified transition consumes the locked-state observation.
        XCTAssertFalse(app.sawScreenLock)

        // Let onUnlock's scheduled timers fire inside this test.
        let drained = expectation(description: "scheduled timers fired")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            drained.fulfill()
        }
        wait(for: [drained], timeout: 5)
    }

    func testForgedUnlockWithoutObservedLockDoesNotClearManualLock() {
        let app = AppDelegate()
        app.ble.unlockRSSI = app.ble.UNLOCK_DISABLED
        app.manualLock = true

        // Simulate an unauthenticated "com.apple.screenIsUnlocked" post from
        // another local process: no trusted locked-state observation this
        // session, so the notification must be ignored entirely.
        app.onUnlock()

        XCTAssertTrue(app.manualLock)
        XCTAssertFalse(app.sawScreenLock)
        // The forged notification must not arm the unlock path either: the
        // manual lock still blocks automatic unlocking.
        XCTAssertFalse(app.canUnlockScreen())
    }

    func testTrustedLockObservationMarksLockedState() {
        let app = AppDelegate()
        XCTAssertFalse(app.sawScreenLock)

        // Screensaver start is a trusted local lock observation.
        app.onScreensaverStart()
        XCTAssertTrue(app.sawScreenLock)

        app.onScreensaverStop()
        // Stopping the screensaver does not erase the observation; the flag
        // is only consumed by a verified unlock transition.
        XCTAssertTrue(app.sawScreenLock)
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