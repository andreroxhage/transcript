import Testing
@testable import TranscribeKit

/// The lamp's LED: it strikes a touch too bright, then settles; off, it dims.
@Suite struct LampLightTests {
    @Test func restsLitWithASoftGlowAndDarkWhenOff() {
        #expect(LampLight.at(10_000, on: true) == LampLight(lit: 1, flash: 0, glow: LampLight.restGlow))
        #expect(LampLight.at(10_000, on: false) == LampLight(lit: 0, flash: 0, glow: 0))
    }

    @Test func startsFromDarkWhenTurnedOn() {
        #expect(LampLight.at(0, on: true) == LampLight(lit: 0, flash: 0, glow: 0))
    }

    @Test func strikesBrighterThanItRests() {
        let peak = LampLight.at(LampLight.peakMs, on: true)
        #expect(peak.lit == 1)
        #expect(peak.flash > 0.3)
        #expect(peak.glow > LampLight.restGlow)
    }

    @Test func settlesByTheEnd() {
        #expect(LampLight.at(LampLight.onMs, on: true) == LampLight.at(10_000, on: true))
        #expect(LampLight.at(LampLight.offMs, on: false) == LampLight.at(10_000, on: false))
    }

    @Test func dimsWithoutAFlash() {
        let half = LampLight.at(LampLight.offMs / 2, on: false)
        #expect(half.flash == 0)
        #expect(half.lit > 0 && half.lit < 1)
    }

    @Test func offMidStrikeStartsFromWhereTheLightIs() {
        let half = LampLight.at(40, on: true)
        #expect(LampLight.at(0, on: false, from: half) == half)
        #expect(LampLight.at(0, on: true, from: half) == half)
    }

    @Test func aLampThatDoesNotStrikeOnlyFadesIn() {
        for ms in stride(from: 0.0, through: 400, by: 10) {
            let light = LampLight.at(ms, on: true, strikes: false)
            #expect(light.flash == 0)
            #expect(light.glow <= LampLight.restGlow)
        }
        #expect(LampLight.at(LampLight.offMs, on: true, strikes: false) == .lit)
    }
}
