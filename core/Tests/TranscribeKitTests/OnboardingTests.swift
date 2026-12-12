import Foundation
import Testing
@testable import TranscribeKit

/// A throwaway store, never `.standard`: the owner's own settings stay untouched.
private func withStore(_ body: (UserDefaults, String) -> Void) {
    let name = "test-\(UUID())"
    let store = UserDefaults(suiteName: name)!
    defer { store.removePersistentDomain(forName: name) }
    body(store, name)
}

@Test func aNewStoreShowsOnboarding() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.shows(store))
    }
}

@Test func aStoreWithSettingsIsAReturningUser() {
    withStore { store, name in
        store.set("sv", forKey: "language")
        Onboarding.markReturning(store, domain: name)
        #expect(store.bool(forKey: Onboarding.key))
        #expect(!Onboarding.shows(store))
    }
}

@Test func onboardingDoesNotShowAfterItEnds() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        Onboarding.finish(store)
        Onboarding.markReturning(store, domain: name)
        #expect(!Onboarding.shows(store))
    }
}

@Test func aNewUserWhoQuitsBeforeAnyStepSeesOnboardingAgain() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        CallAudio.switchOnOnce(store)  // the first launch writes the store
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.shows(store))
    }
}
