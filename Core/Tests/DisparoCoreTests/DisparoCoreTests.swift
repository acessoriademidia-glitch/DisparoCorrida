import XCTest
@testable import DisparoCore

final class DisparoCoreTests: XCTestCase {
    private func run(_ tracker: RunnerTracker, frames: Int, fps: Double = 30,
                     _ people: (Double) -> [PersonBox]) -> [Double] {
        var shots: [Double] = []
        for i in 0..<frames {
            let t = Double(i) / fps
            if tracker.update(people(t), at: t).shouldShoot { shots.append(t) }
        }
        return shots
    }

    private func box(_ x: Double, h: Double = 0.4) -> PersonBox {
        PersonBox(x: x - 0.06, y: 0.7 - h, width: 0.12, height: h)
    }

    func testRunnerFiresOnceBeforeLine() {
        let k = RunnerTracker()
        k.settings.lead = 0.1
        let shots = run(k, frames: 60) { [self.box(0.05 + 0.5 * $0)] }
        XCTAssertEqual(shots.count, 1)
        XCTAssertEqual(shots[0], 0.8, accuracy: 0.05) // cruza em 0,9 s; dispara 0,1 s antes
        XCTAssertEqual(k.total, 1)
    }

    func testDirectionFilter() {
        let k = RunnerTracker()
        k.settings.direction = .rightToLeft
        XCTAssertEqual(run(k, frames: 60) { [self.box(0.05 + 0.5 * $0)] }.count, 0)
        let j = RunnerTracker()
        j.settings.direction = .rightToLeft
        XCTAssertEqual(run(j, frames: 60) { [self.box(0.95 - 0.5 * $0)] }.count, 1)
    }

    func testStandingPersonNeverFires() {
        let k = RunnerTracker()
        let shots = run(k, frames: 300) { [self.box(0.5 + 0.01 * sin($0 * 9))] }
        XCTAssertEqual(shots.count, 0)
    }

    func testTwoRunnersTogetherShareOneShot() {
        let k = RunnerTracker()
        let shots = run(k, frames: 60) { [self.box(0.05 + 0.5 * $0), self.box(0.05 + 0.5 * $0 - 0.13)] }
        XCTAssertEqual(k.total, 2)
        XCTAssertEqual(shots.count, 1)
    }

    func testSmallPeopleIgnored() {
        let k = RunnerTracker()
        XCTAssertEqual(run(k, frames: 60) { [self.box(0.05 + 0.5 * $0, h: 0.08)] }.count, 0)
    }

    func testApproach() {
        let k = RunnerTracker()
        k.settings.mode = .approach
        k.settings.lead = 0
        let shots = run(k, frames: 90) { [self.box(0.5, h: 0.2 + 0.25 * $0)] }
        XCTAssertEqual(shots.count, 1)
        XCTAssertEqual(shots[0], 1.6, accuracy: 0.07)
    }

    func testCommandBytes() {
        let d = PTPCodec.command(PTPOp.remoteReleaseOn, transaction: 7, params: [2, 0])
        XCTAssertEqual([UInt8](d), [20, 0, 0, 0, 1, 0, 0x28, 0x91, 7, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0])
    }

    func testResponse() {
        let ok = Data([12, 0, 0, 0, 3, 0, 0x01, 0x20, 7, 0, 0, 0])
        XCTAssertEqual(PTPCodec.response(in: ok)?.isOK, true)
        XCTAssertNil(PTPCodec.response(in: Data()))
    }

    func testCaptureDestination() {
        var d = Data()
        for v: UInt32 in [16, 0xC189, 0xD11C, 4, 28, 0xC18A, 0xD11C, 3, 2, 4, 2] { PTPCodec.append32(&d, v) }
        var c = CanonCaptureDestination()
        c.apply(eventData: d)
        XCTAssertEqual(c.cardFix, 2)
    }

    func testCCAPI() {
        let json = """
        {"ver100":[{"url":"http://192.168.1.2:8080/ccapi/ver100/shooting/control/shutterbutton","post":true},
        {"path":"/shooting/control/shutterbutton/manual","post":true}]}
        """
        let s = CCAPIShutter(discovery: Data(json.utf8))
        XCTAssertEqual(s.simplePath, "/ccapi/ver100/shooting/control/shutterbutton")
        XCTAssertEqual(s.manualPath, "/ccapi/ver100/shooting/control/shutterbutton/manual")
        XCTAssertEqual(CCAPIShutter.baseURL(from: "192.168.1.2")?.absoluteString, "http://192.168.1.2:8080")
    }
}
