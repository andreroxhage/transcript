import Foundation

/// The first launch's steps (S44): shown once, never to a returning user.
public enum Onboarding {
    public static let key = "onboarded"

    /// A store with settings but no `onboarded` belongs to someone who used the app before onboarding: they never see it (S44-D5).
    /// `domain`: the store's own (for `.standard`, the bundle id). Call it before anything else writes the store.
    public static func markReturning(_ defaults: UserDefaults, domain: String) {
        guard defaults.object(forKey: key) == nil else { return }
        // An empty store is a new user: false keeps them new on the next launch, after the app has written the store.
        defaults.set(defaults.persistentDomain(forName: domain)?.isEmpty == false, forKey: key)
    }

    /// Done, skipped to the end, or closed: the rest is done later from Settings (S44-D6).
    public static func finish(_ defaults: UserDefaults) { defaults.set(true, forKey: key) }

    public static func shows(_ defaults: UserDefaults) -> Bool { !defaults.bool(forKey: key) }
}
