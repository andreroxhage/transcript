import Foundation
import Testing
@testable import TranscribeKit

/// A throwaway store, never `.standard`: the owner's own settings stay untouched.
private func withStore(_ body: (UserDefaults) -> Void) {
    let name = "test-\(UUID())"
    let store = UserDefaults(suiteName: name)!
    defer { store.removePersistentDomain(forName: name) }
    body(store)
}

@Test func callAudioThatWasOffIsSwitchedOn() {
    withStore { store in
        store.set(false, forKey: CallAudio.key)
        CallAudio.switchOnOnce(store)
        #expect(store.bool(forKey: CallAudio.key))
    }
}

@Test func aNewStoreHasCallAudioOn() {
    withStore { store in
        CallAudio.switchOnOnce(store)
        #expect(store.bool(forKey: CallAudio.key))
    }
}

@Test func callAudioTheOwnerTurnedOffStaysOff() {
    withStore { store in
        CallAudio.switchOnOnce(store)
        store.set(false, forKey: CallAudio.key)
        CallAudio.switchOnOnce(store)
        #expect(!store.bool(forKey: CallAudio.key))
    }
}
