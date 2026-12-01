import XCTest
@testable import DirectorViewfinder

/// Mismos casos que tools/validate_lensmath.py (validado en Python).
final class LensMathTests: XCTestCase {

    func testFiftyMillimetreFullFrame() {
        let f = LensMath.fieldOfView(widthMM: 36, heightMM: 24, focalMM: 50)
        XCTAssertEqual(f.horizontal, 39.60, accuracy: 0.01)
        XCTAssertEqual(f.vertical, 26.99, accuracy: 0.01)
        XCTAssertEqual(f.diagonal, 46.79, accuracy: 0.01)
        XCTAssertEqual(f.desqueezedAspect, 1.5, accuracy: 1e-9)
    }

    func testThirtyFiveOnSuper35() {
        XCTAssertEqual(LensMath.angleOfView(dimensionMM: 24.89, focalMM: 35), 39.14, accuracy: 0.01)
    }

    func testTwentyFourFullFrame() {
        XCTAssertEqual(LensMath.angleOfView(dimensionMM: 36, focalMM: 24), 73.74, accuracy: 0.01)
    }

    func testFocalForAngleRoundTrip() {
        XCTAssertEqual(LensMath.focalLength(forAngle: 39.5978, dimensionMM: 36), 50.0, accuracy: 0.01)
    }

    func testCropFactors() {
        XCTAssertEqual(LensMath.cropFactor(widthMM: 24.89, heightMM: 14.0), 1.515, accuracy: 0.002)
        XCTAssertEqual(LensMath.cropFactor(widthMM: 17.3, heightMM: 13.0), 2.0, accuracy: 0.01)
        XCTAssertEqual(LensMath.cropFactor(widthMM: 23.5, heightMM: 15.6), 1.534, accuracy: 0.002)
        XCTAssertEqual(LensMath.cropFactor(widthMM: 36, heightMM: 24), 1.0, accuracy: 1e-9)
    }

    func testAnamorphicTwoX() {
        // 50 mm 2x sobre 2.8K 4:3 ALEXA Mini (23.76 x 17.82 mm)
        let f = LensMath.fieldOfView(widthMM: 23.76, heightMM: 17.82, focalMM: 50, squeeze: 2.0)
        XCTAssertEqual(f.horizontal, 50.83, accuracy: 0.01)
        XCTAssertEqual(f.desqueezedAspect, 2.667, accuracy: 0.001)
    }

    func testHorizontalEquivalentWithSqueeze() {
        XCTAssertEqual(LensMath.horizontalEquivalentFocal(focalMM: 35, widthMM: 23.5, squeeze: 1.33), 40.31, accuracy: 0.01)
    }

    // MARK: - Móvil

    let uw = LensMath.PhoneLens(id: "uw", horizontalFOV: 106, aspect: 4.0 / 3.0, minZoom: 1, maxZoom: 10)
    let wide = LensMath.PhoneLens(id: "wide", horizontalFOV: 70, aspect: 4.0 / 3.0, minZoom: 1, maxZoom: 10)
    let tele = LensMath.PhoneLens(id: "tele", horizontalFOV: 17, aspect: 4.0 / 3.0, minZoom: 1, maxZoom: 10)

    func testPhoneVerticalFOV() {
        XCTAssertEqual(wide.verticalFOV, 55.41, accuracy: 0.01)
    }

    func testSolveFiftyOnWide() {
        let f = LensMath.fieldOfView(widthMM: 36, heightMM: 24, focalMM: 50)
        let s = LensMath.solve(targetHorizontalFOV: f.horizontal, targetVerticalFOV: f.vertical, on: wide)
        XCTAssertEqual(s.zoomFactor, 1.9450, accuracy: 0.001)
        XCTAssertEqual(s.frameWidthFraction, 1.0, accuracy: 1e-6)
        XCTAssertEqual(s.frameHeightFraction, 0.8889, accuracy: 0.001)
        XCTAssertFalse(s.isOutOfRange)
        XCTAssertFalse(s.exceedsMaxZoom)
    }

    private func choose(_ focal: Double) -> LensMath.ViewfinderSolution? {
        let f = LensMath.fieldOfView(widthMM: 36, heightMM: 24, focalMM: focal)
        return LensMath.chooseLens(targetHorizontalFOV: f.horizontal, targetVerticalFOV: f.vertical, lenses: [uw, wide, tele])
    }

    func testChooseLens() {
        XCTAssertEqual(choose(50)?.lensID, "wide")
        XCTAssertEqual(choose(18)?.lensID, "uw")
        XCTAssertEqual(choose(200)?.lensID, "tele")
        XCTAssertEqual(choose(200)?.zoomFactor ?? 0, 1.6606, accuracy: 0.001)
    }

    func testOutOfRangeWiderThanUltraWide() {
        let s = choose(12)   // 112.6° H en full frame > 106° del móvil
        XCTAssertEqual(s?.lensID, "uw")
        XCTAssertEqual(s?.isOutOfRange, true)
        XCTAssertEqual(s?.zoomFactor ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertEqual(s?.frameWidthFraction ?? 0, 1.1303, accuracy: 0.001)
    }

    func testExceedsMaxZoom() {
        XCTAssertEqual(choose(2000)?.exceedsMaxZoom, true)
    }

    // MARK: - Máscaras

    func testDeliveryFractions() {
        XCTAssertEqual(LensMath.deliveryFraction(captureAspect: 16.0 / 9.0, deliveryAspect: 2.39).height, 0.7438, accuracy: 0.001)
        XCTAssertEqual(LensMath.deliveryFraction(captureAspect: 16.0 / 9.0, deliveryAspect: 9.0 / 16.0).width, 0.3164, accuracy: 0.001)
        XCTAssertEqual(LensMath.deliveryFraction(captureAspect: 1.5, deliveryAspect: 1.85).height, 0.8108, accuracy: 0.001)
    }

    func testVignetting() {
        XCTAssertTrue(LensMath.vignettes(imageCircleMM: 31.1, widthMM: 36, heightMM: 24))
        XCTAssertFalse(LensMath.vignettes(imageCircleMM: 46.3, widthMM: 36, heightMM: 24))
        XCTAssertFalse(LensMath.vignettes(imageCircleMM: 0, widthMM: 36, heightMM: 24))
    }
}
