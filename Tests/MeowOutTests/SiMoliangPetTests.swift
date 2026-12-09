import XCTest
import SwiftUI
@testable import MeowOut

@MainActor
final class SiMoliangPetTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: AppState.Keys.selectedPet.rawValue)
    }

    override func tearDown() {
        super.tearDown()
        UserDefaults.standard.removeObject(forKey: AppState.Keys.selectedPet.rawValue)
    }

    func testSiMoliangSpriteAssetsLoadFromBundle() {
        XCTAssertNotNil(SiMoliangSpriteAssets.bodyImage, "si_body.png must load from bundle")
        XCTAssertNotNil(SiMoliangSpriteAssets.moliangImage, "si_moliang.png must load from bundle")
    }

    func testSiMoliangPetTypePersistenceAndLocalization() {
        let state = AppState()
        state.selectedPet = .siMoliang

        let reloaded = AppState()
        XCTAssertEqual(reloaded.selectedPet, .siMoliang)
        XCTAssertEqual(AppState.PetType.siMoliang.localizationKey, "pet_name_si_moliang")
        XCTAssertEqual(I18n.localized(AppState.PetType.siMoliang.localizationKey, language: .zhHans), "祀·墨魉")
        XCTAssertEqual(I18n.localized(AppState.PetType.siMoliang.localizationKey, language: .en), "Si & Moliang")
    }

    func testTrayIconRendererGeneratesFramesForSiMoliang() {
        let state = AppState()
        state.selectedPet = .siMoliang
        state.useClassicTrayIcon = false
        state.currentState = .working
        state.isWalking = true

        let renderer = TrayIconRenderer()
        let refreshedLight = renderer.refreshIfNeeded(appState: state, colorScheme: .light)
        XCTAssertTrue(refreshedLight)
        XCTAssertNotNil(renderer.staticCache)
        XCTAssertEqual(renderer.frameCache.count, 5)
        for i in 0..<5 {
            XCTAssertNotNil(renderer.frameCache[i], "Frame \(i) should render for SiMoliang")
        }

        let refreshedDark = renderer.refreshIfNeeded(appState: state, colorScheme: .dark)
        XCTAssertTrue(refreshedDark)
        XCTAssertNotNil(renderer.staticCache)
    }

    func testSiMoliangCanvasViewRendersAcrossPoses() {
        let poses: [(String, ClawdPose, Bool, TimeInterval)] = [
            ("rest", .rest, false, 0.0),
            ("walk", .rest, true, 0.22),
            ("wave", .wave, false, 0.4),
            ("sleeping", .sleeping, false, 0.0)
        ]

        for (label, pose, walking, t) in poses {
            let view = SiMoliangCanvasView(pose: pose, height: 40, isWalking: walking, now: t)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2.0
            XCTAssertNotNil(renderer.cgImage, "SiMoliangCanvasView failed to render pose \(label)")
        }
    }
}
