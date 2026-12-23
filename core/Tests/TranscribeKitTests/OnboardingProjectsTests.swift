import CoreGraphics
import Foundation
import Testing
@testable import TranscribeKit

@Test func aFolderThatTakesNoNewFileCantBeWritten() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "OnboardingProjectsTests-\(UUID().uuidString)")
    let locked = dir.appending(path: "locked")
    try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        try? FileManager.default.removeItem(at: dir)
    }
    #expect(Projects.state(of: locked.path, checksWriting: true) == .cantWrite)
    #expect(Projects.state(of: dir.path, checksWriting: true) == .present)
    #expect(Projects.state(of: dir.appending(path: "gone").path, checksWriting: true) == .missing)
    // The record guard and Settings do not check writing yet (decision 17, parked).
    #expect(Projects.state(of: locked.path) == .present)
}

@Test func oneProjectIsOneWideFolderInTheMiddle() {
    let layout = ProjectsLayout.for(count: 1)
    #expect(layout.folders == [CGRect(x: 124, y: 226, width: 248, height: 166)])
    #expect(layout.front == 132 && !layout.small && !layout.scrolls)
}

@Test func twoToFiveProjectsStandInARow() {
    #expect(ProjectsLayout.for(count: 2).folders == [CGRect(x: 24, y: 238, width: 208, height: 154), CGRect(x: 264, y: 238, width: 208, height: 154)])
    #expect(ProjectsLayout.for(count: 3).folders.map(\.minX) == [24, 180, 336])
    #expect(ProjectsLayout.for(count: 3).folders.allSatisfy { $0.width == 136 })
    let five = ProjectsLayout.for(count: 5)
    #expect(five.folders.count == 5 && five.front == 120 && !five.small)
    // The row fills the well's inside, 24 from each side.
    #expect(five.folders.first!.minX == 24 && five.folders.last!.maxX <= 472)
}

@Test func sixOrMoreProjectsFillAGridOfFour() {
    let eight = ProjectsLayout.for(count: 8)
    #expect(eight.small && eight.front == 84 && !eight.scrolls)
    #expect(eight.folders[0] == CGRect(x: 24, y: 150, width: 100, height: 112))
    #expect(eight.folders[3].minX == 372)
    #expect(eight.folders[4] == CGRect(x: 24, y: 286, width: 100, height: 112))
    // More than two rows: the well scrolls by rows.
    let nine = ProjectsLayout.for(count: 9)
    #expect(nine.scrolls && nine.folders[8].minY == 422)
}

@Test func theAppsOwnFolderIsThereBeforeItsFirstRecording() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "OnboardingProjectsTests-\(UUID().uuidString)")
    let real = dir.appending(path: "Support"), link = dir.appending(path: "Link")
    try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    defer { try? FileManager.default.removeItem(at: dir) }
    let own = real.appending(path: "Recordings").path
    // Not made yet, however its path is written: a trailing slash, through a link, from "~".
    #expect(Projects.stepState(of: own, own: own) == .present)
    #expect(Projects.stepState(of: own + "/", own: own) == .present)
    #expect(Projects.stepState(of: link.appending(path: "Recordings").path, own: own) == .present)
    #expect(Projects.stepState(of: "~/Support/Recordings", own: own, home: dir.path) == .present)
    #expect(Projects.stepState(of: dir.path + "/Support/../Support/Recordings", own: own) == .present)
    // Any other folder that is not there is gone.
    #expect(Projects.stepState(of: real.appending(path: "Other").path, own: own) == .missing)
    #expect(Projects.stepState(of: real.path, own: own) == .present)
}

@Test func theProjectListScrollsPastFourRows() {
    #expect(!ProjectsLayout.listScrolls(1) && !ProjectsLayout.listScrolls(4))
    #expect(ProjectsLayout.listScrolls(5) && ProjectsLayout.listScrolls(8))
    #expect(ProjectsLayout.listHeight(problem: false) == 280 && ProjectsLayout.listHeight(problem: true) == 220)
}

@Test func withAProblemShownTheListScrollsPastThreeRows() {
    // Four rows (245) are taller than the 220 the list keeps with a problem under it.
    #expect(!ProjectsLayout.listScrolls(3, problem: true) && ProjectsLayout.listScrolls(4, problem: true))
}

@Test func theScrollingListCutsARowAtItsFoot() {
    // A row of 61 shows partly at the foot, so the list reads as one that scrolls.
    for problem in [false, true] {
        let cut = ProjectsLayout.listHeight(problem: problem).truncatingRemainder(dividingBy: 61)
        #expect(cut >= 20 && cut <= 41)
    }
}
