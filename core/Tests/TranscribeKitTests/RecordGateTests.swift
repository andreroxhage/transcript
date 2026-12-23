import Foundation
import Testing
@testable import TranscribeKit

/// A Mac where Record works: access given, one microphone, the lid open, room on the disk, call audio off.
private let fine = RecordGate.Facts(microphone: .allowed, callAudioOn: false, callAudio: nil, inputs: 1, builtInWithLidClosed: false,
                                    freeBytes: 50_000_000_000, heardNoSound: false, busy: false, projectGone: false, testing: false)

private func with(_ change: (inout RecordGate.Facts) -> Void) -> RecordGate {
    var facts = fine
    change(&facts)
    return RecordGate(facts)
}

@Test func aMacThatCanRecordIsReady() {
    #expect(RecordGate(fine) == .ready)
    #expect(RecordGate(fine).recordOn)
    #expect(RecordGate(fine).reason == nil)
}

@Test func whatMacOSHasNotDecidedIsAskedAtThePressNotBlocked() {
    #expect(with { $0.microphone = .notAsked } == .ready)
    #expect(with { $0.callAudioOn = true; $0.callAudio = nil } == .ready)
    #expect(with { $0.callAudioOn = true; $0.callAudio = true } == .ready)
}

@Test func eachThingRecordCannotDoTurnsItOff() {
    #expect(with { $0.microphone = .denied } == .blocked(.microphoneDenied))
    #expect(with { $0.microphone = .restricted } == .blocked(.microphoneRestricted))
    #expect(with { $0.inputs = 0 } == .blocked(.noMicrophone))
    #expect(with { $0.builtInWithLidClosed = true } == .blocked(.lidClosed))
    #expect(with { $0.callAudioOn = true; $0.callAudio = false } == .blocked(.callAudioDenied))
    #expect(with { $0.freeBytes = 299_000_000 } == .blocked(.diskFull))
    #expect(with { $0.projectGone = true } == .blocked(.projectGone))
    #expect(with { $0.busy = true } == .blocked(.busy))
    #expect(with { $0.testing = true } == .blocked(.testing))
    #expect(!with { $0.microphone = .denied }.recordOn)
}

@Test func callAudioRefusedOnlyBlocksWhileItIsOn() {
    #expect(with { $0.callAudioOn = false; $0.callAudio = false } == .ready)
}

@Test func aFreeSpaceThatCannotBeReadDoesNotBlock() {
    #expect(with { $0.freeBytes = nil } == .ready)
    #expect(with { $0.freeBytes = RecordGate.leastFreeBytes } == .ready)
}

@Test func noSoundLastTimeWarnsAndRecordStaysOn() {
    let gate = with { $0.heardNoSound = true }
    #expect(gate == .warns(.noSound))
    #expect(gate.recordOn)
    #expect(gate.reason == .noSound)
}

@Test func aModelIsNeverAskedFor() {
    // The facts have no model: a meeting must not wait on one (S58 case 11).
    #expect(RecordGate(fine) == .ready)
}

@Test func oneReasonShowsAtATimeInTheOrderOfThePlan() {
    var all = fine
    all.projectGone = true; all.busy = true; all.microphone = .restricted; all.inputs = 0; all.builtInWithLidClosed = true
    all.callAudioOn = true; all.callAudio = false; all.freeBytes = 0; all.heardNoSound = true; all.testing = true
    var shown: [RecordGate.Reason] = []
    let fixes: [(inout RecordGate.Facts) -> Void] = [
        { $0.projectGone = false }, { $0.busy = false }, { $0.testing = false }, { $0.microphone = .denied }, { $0.microphone = .allowed },
        { $0.inputs = 1 }, { $0.builtInWithLidClosed = false }, { $0.callAudio = true }, { $0.freeBytes = nil }, { $0.heardNoSound = false },
    ]
    for fix in fixes {
        if let reason = RecordGate(all).reason { shown.append(reason) }
        fix(&all)
    }
    #expect(shown == [.projectGone, .busy, .testing, .microphoneRestricted, .microphoneDenied, .noMicrophone, .lidClosed, .callAudioDenied,
                      .diskFull, .noSound])
    #expect(RecordGate(all) == .ready)
}

@Test func theBlocksTheAppCanOpenHaveAFixAndTheRestNone() {
    #expect(RecordGate.Reason.microphoneDenied.fix == .allowMicrophone)
    #expect(RecordGate.Reason.callAudioDenied.fix == .allowCallAudio)
    #expect(RecordGate.Reason.diskFull.fix == .manageStorage)
    #expect(RecordGate.Reason.noSound.fix == .checkMicrophoneAccess)
    for reason in [RecordGate.Reason.microphoneRestricted, .noMicrophone, .lidClosed, .projectGone, .busy, .testing] {
        #expect(reason.fix == nil)
    }
}

@Test func eachFixNamesItsActionAndOpensItsPane() {
    #expect(RecordGate.Fix.allowMicrophone.title == "Allow Microphone…")
    #expect(RecordGate.Fix.allowCallAudio.title == "Allow Call Audio…")
    #expect(RecordGate.Fix.manageStorage.title == "Manage Storage…")
    #expect(RecordGate.Fix.checkMicrophoneAccess.title == "Check Access…")
    #expect(RecordGate.Fix.allowMicrophone.settings == URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"))
    #expect(RecordGate.Fix.checkMicrophoneAccess.settings == RecordGate.Fix.allowMicrophone.settings)
    #expect(RecordGate.Fix.allowCallAudio.settings == URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"))
    #expect(RecordGate.Fix.manageStorage.settings == URL(string: "x-apple.systempreferences:com.apple.settings.Storage"))
}

@Test func theStartPageSaysTheProblemAndItsFixInTheBoardsWords() {
    let app = "Transcript"
    #expect(RecordGate.Reason.microphoneDenied.status == "Microphone not allowed")
    #expect(RecordGate.Reason.microphoneDenied.line(app: app) == "Allow Transcript in System Settings › Privacy & Security › Microphone.")
    #expect(RecordGate.Reason.microphoneRestricted.status == "Microphone blocked on this Mac")
    #expect(RecordGate.Reason.microphoneRestricted.line(app: app) == "The person who manages this Mac has turned the microphone off. You can still transcribe a file.")
    #expect(RecordGate.Reason.noMicrophone.status == "No microphone")
    #expect(RecordGate.Reason.noMicrophone.line(app: app) == "Connect a microphone to record.")
    #expect(RecordGate.Reason.lidClosed.status == "Built-in microphone off")
    #expect(RecordGate.Reason.lidClosed.line(app: app) == "The lid is closed. Open it, or choose another microphone.")
    #expect(RecordGate.Reason.callAudioDenied.status == "Call audio not allowed")
    #expect(RecordGate.Reason.callAudioDenied.line(app: app) == "Allow Transcript under System Audio Recording Only, or turn off Record call audio in Settings › General.")
    #expect(RecordGate.Reason.diskFull.status == "Disk almost full")
    #expect(RecordGate.Reason.diskFull.line(app: app) == "Less than 300 MB is free. Free some space to record.")
    #expect(RecordGate.Reason.noSound.status == "No sound from the microphone")
    #expect(RecordGate.Reason.noSound.line(app: app) == "Check that Transcript is on in System Settings › Privacy & Security › Microphone.")
    // The project's and the transient reasons keep their own words, or none.
    for reason in [RecordGate.Reason.projectGone, .busy, .testing] {
        #expect(reason.status == nil)
        #expect(reason.line(app: app) == nil)
    }
}

@Test func testMicrophoneIsOffWhereItCannotHear() {
    for reason in [RecordGate.Reason.microphoneDenied, .microphoneRestricted, .noMicrophone, .lidClosed] { #expect(!reason.testMicrophoneOn) }
    for reason in [RecordGate.Reason.callAudioDenied, .diskFull, .noSound, .projectGone] { #expect(reason.testMicrophoneOn) }
}

@Test func theRecordMenuItemLeadsToTheFixWhenRecordIsOff() {
    #expect(RecordGate(fine).menuItem(recording: false) == .init(title: "Record", enabled: true, fix: nil))
    #expect(RecordGate(fine).menuItem(recording: true) == .init(title: "Stop Recording", enabled: true, fix: nil))
    #expect(with { $0.microphone = .denied }.menuItem(recording: false) == .init(title: "Allow Microphone…", enabled: true, fix: .allowMicrophone))
    #expect(with { $0.inputs = 0 }.menuItem(recording: false) == .init(title: "Record", enabled: false, fix: nil))
    #expect(with { $0.heardNoSound = true }.menuItem(recording: false) == .init(title: "Record", enabled: true, fix: nil))
    // Stop is never blocked.
    #expect(with { $0.microphone = .denied }.menuItem(recording: true) == .init(title: "Stop Recording", enabled: true, fix: nil))
}

@Test func onlyTheLidAndTheDiskNeedTheTwoSecondCheck() {
    #expect(with { $0.builtInWithLidClosed = true }.checksAgain)
    #expect(with { $0.freeBytes = 0 }.checksAgain)
    #expect(!with { $0.microphone = .denied }.checksAgain)
    #expect(!RecordGate(fine).checksAgain)
}

// MARK: The probe of the first seconds (S58 case 10a)

@Test func twoSecondsOfDigitalSilenceIsNoMicrophone() {
    var probe = SilenceProbe()
    for tenth in 0...22 { #expect(probe.add(-160, at: Double(tenth) / 10) == .listening) }
    #expect(probe.add(-160, at: 2.3) == .noSound)
}

@Test func anySoundEndsTheProbe() {
    var probe = SilenceProbe()
    #expect(probe.add(-160, at: 0.5) == .listening)
    #expect(probe.add(-91, at: 0.6) == .sound)  // a muted microphone still hums: it is not stopped
    #expect(probe.add(-160, at: 2.5) == .sound)  // once heard, it stays heard
}

@Test func theFirstThreeTenthsAreNotCounted() {
    // A start-up click on a device that sends zeros is not sound.
    var probe = SilenceProbe()
    #expect(probe.add(-60, at: 0.1) == .listening)
    #expect(probe.add(-60, at: 0.3) == .sound)
}

@Test func theProbeNeedsTwoSecondsBeforeItSaysNoSound() {
    // Few, late readings: still two seconds after the first three tenths, not twenty readings.
    var probe = SilenceProbe()
    #expect(probe.add(-160, at: 2.2) == .listening)
    #expect(probe.add(-160, at: 2.4) == .noSound)
}

// MARK: The line under 0:00 (S58 task 8)

@Test func theStartLineSaysTheModelIsDownloading() {
    let run = StartDisplay.Download(title: "KB-Whisper Large", done: 0.42, failed: false)
    #expect(StartDisplay.line(download: run, onboarding: false) == "Downloading KB-Whisper Large… 42 %")
    #expect(StartDisplay.downloading("KB-Whisper Large", 0.999) == "Downloading KB-Whisper Large… 99 %")
}

@Test func withoutARunningDownloadTheStartLineIsThePrivacyFact() {
    let privacy = "Everything stays on this Mac."
    #expect(StartDisplay.line(download: nil, onboarding: false) == privacy)
    // A failed download is the file-ready screen's to say, with Try Again.
    #expect(StartDisplay.line(download: .init(title: "KB-Whisper Large", done: 0.42, failed: true), onboarding: false) == privacy)
    // Onboarding has its own download line.
    #expect(StartDisplay.line(download: .init(title: "KB-Whisper Large", done: 0.42, failed: false), onboarding: true) == privacy)
}
