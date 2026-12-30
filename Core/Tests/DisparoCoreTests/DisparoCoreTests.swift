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

    func testCountdownToTheLine() {
        let k = RunnerTracker()
        k.settings.lead = 0
        for i in 0..<10 { k.update([box(0.1 + 0.5 * Double(i) / 30)], at: Double(i) / 30) }
        // Centro em 0,25; faltam 0,25 da tela a 0,5 por segundo.
        XCTAssertEqual(k.timeToPhoto(k.tracks[0]) ?? 0, 0.5, accuracy: 0.02)
        k.settings.direction = .rightToLeft
        XCTAssertNil(k.timeToPhoto(k.tracks[0]))
        k.settings.direction = .both
        k.settings.lineX = 0.1
        XCTAssertNil(k.timeToPhoto(k.tracks[0]))
    }

    func testFocusModeEvent() {
        var d = Data()
        for v: UInt32 in [16, 0xC189, 0xD108, 0, 16, 0xC189, 0xD1B0, 3, 16, 0xC189, 0xD108, 1, 8, 0] { PTPCodec.append32(&d, v) }
        XCTAssertEqual(CanonEvents.value(of: CanonFocus.property, in: d), CanonFocus.servo)
        XCTAssertNil(CanonEvents.value(of: CanonFocus.property, in: Data()))
    }

    func testSecondRunnerSurvivesPhotoBlackout() {
        // A imagem da Canon para por 0,6 s depois da primeira foto; o segundo corredor vem logo atrás.
        let k = RunnerTracker()
        k.maxGap = 0.9
        k.aspect = 1.5
        k.settings.lead = 0
        var shots: [Double] = []
        for i in 0..<90 {
            let t = Double(i) / 30
            if let first = shots.first, t > first, t < first + 0.6 { continue }
            if k.update([box(0.05 + 0.5 * t), box(-0.4 + 0.5 * t)], at: t).shouldShoot { shots.append(t) }
        }
        XCTAssertEqual(shots.count, 2)
        XCTAssertEqual(k.total, 2)
    }

    private func block(_ type: UInt32, _ bytes: [UInt8]) -> Data {
        var d = Data()
        PTPCodec.append32(&d, UInt32(8 + bytes.count))
        PTPCodec.append32(&d, type)
        d.append(contentsOf: bytes)
        return d
    }

    func testLiveViewJPEG() {
        let jpeg: [UInt8] = [0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]
        for type: UInt32 in [1, 9, 11] {
            let data = block(3, [7, 8, 9]) + block(type, jpeg) + block(14, [0, 0, 0, 0])
            XCTAssertEqual(CanonLiveView.jpeg(in: data).map { [UInt8]($0) }, jpeg)
            // Pedaço de um bloco maior: os índices de Data não começam em zero.
            let slice = (Data([9, 9, 9]) + data).dropFirst(3)
            XCTAssertEqual(CanonLiveView.jpeg(in: slice).map { [UInt8]($0) }, jpeg)
        }
        var header = Data()
        PTPCodec.append32(&header, 27)
        PTPCodec.append16(&header, 2)
        PTPCodec.append16(&header, PTPOp.getViewFinderData)
        PTPCodec.append32(&header, 5)
        XCTAssertEqual(CanonLiveView.jpeg(in: header + block(1, jpeg)).map { [UInt8]($0) }, jpeg)
    }

    func testLiveViewRejectsBrokenData() {
        XCTAssertNil(CanonLiveView.jpeg(in: Data()))
        XCTAssertNil(CanonLiveView.jpeg(in: Data([30, 0, 0, 0, 1, 0, 0, 0, 0xFF, 0xD8])))
        XCTAssertNil(CanonLiveView.jpeg(in: Data([0, 0, 0, 0, 1, 0, 0, 0, 0xFF, 0xD8])))
        XCTAssertNil(CanonLiveView.jpeg(in: Data([255, 255, 255, 255, 1, 0, 0, 0, 0xFF, 0xD8])))
        XCTAssertNil(CanonLiveView.jpeg(in: block(1, [0, 1, 2, 3, 4, 5])))
    }

    func testBigDataIsNeverAResponse() {
        XCTAssertNil(PTPCodec.response(in: block(3, [UInt8](repeating: 1, count: 200))))
        XCTAssertTrue(PTPResponse(code: 0xA102).isTemporary)
        XCTAssertFalse(PTPResponse(code: 0x2005).isTemporary)
    }

    func testLiveViewOutputEvent() {
        var d = Data()
        for v: UInt32 in [16, 0xC189, 0xD1B0, 1, 16, 0xC189, 0xD11C, 4, 8, 0] { PTPCodec.append32(&d, v) }
        XCTAssertEqual(CanonLiveView.output(in: d), 1)
        XCTAssertNil(CanonLiveView.output(in: Data()))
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
        {"path":"/shooting/control/shutterbutton/manual","post":true},
        {"path":"/shooting/liveview","post":true},{"path":"/shooting/liveview/flip","get":true}]}
        """
        let s = CCAPIShutter(discovery: Data(json.utf8))
        XCTAssertEqual(s.simplePath, "/ccapi/ver100/shooting/control/shutterbutton")
        XCTAssertEqual(s.manualPath, "/ccapi/ver100/shooting/control/shutterbutton/manual")
        XCTAssertEqual(s.livePath, "/ccapi/ver100/shooting/liveview")
        XCTAssertEqual(s.framePath, "/ccapi/ver100/shooting/liveview/flip")
        XCTAssertNil(s.focusPath)
        let focus = CCAPIShutter.servo(in: Data(#"{"value":"oneshot","ability":["oneshot","servo"]}"#.utf8))
        XCTAssertEqual(focus?.current, "oneshot")
        XCTAssertEqual(focus?.servo, "servo")
        XCTAssertNil(CCAPIShutter.servo(in: Data(#"{"value":"manual","ability":[]}"#.utf8)))
        XCTAssertEqual(CCAPIShutter.baseURL(from: "192.168.1.2")?.absoluteString, "http://192.168.1.2:8080")
    }
}
