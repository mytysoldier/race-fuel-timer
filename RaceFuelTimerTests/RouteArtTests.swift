import CoreLocation
import Foundation
import ImageIO
import Testing
import UIKit
@testable import RaceFuelTimer

@Test func 選択写真は位置情報を引き継がず画像として読み込める() throws {
    // Arrange
    let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }
    let source = try #require(image.cgImage)
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, source, [kCGImagePropertyGPSDictionary: [
        kCGImagePropertyGPSLatitude: 35.0,
        kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: 139.0,
        kCGImagePropertyGPSLongitudeRef: "E"
    ]] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    let input = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let inputProperties = try #require(CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any])
    #expect(inputProperties[kCGImagePropertyGPSDictionary] != nil)

    // Act
    let result = try #require(RouteArtView.backgroundImage(from: data as Data))
    let png = try #require(result.pngData())
    let output = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let properties = try #require(CGImageSourceCopyPropertiesAtIndex(output, 0, nil) as? [CFString: Any])

    // Assert
    #expect(properties[kCGImagePropertyGPSDictionary] == nil)
    #expect(result.size.width > 0)
}

@Test func 壊れた写真は読み込みに失敗する() {
    // Arrange
    let data = Data("invalid".utf8)

    // Act
    let result = RouteArtView.backgroundImage(from: data)

    // Assert
    #expect(result == nil)
}

@Test func 大きな写真は描画用に縮小して読み込む() throws {
    // Arrange
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 100), format: format).image { context in
        UIColor.blue.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 3000, height: 100))
    }
    let data = try #require(image.pngData())

    // Act
    let result = try #require(RouteArtView.backgroundImage(from: data))

    // Assert
    #expect(result.size.width <= 2400)
    #expect(result.size.height > 0)
}

@Test func 開始地点を横切る線は保護後に結ばれない() {
    // Arrange
    let points = [CLLocationCoordinate2D(latitude: 0, longitude: 0),
                  CLLocationCoordinate2D(latitude: 0, longitude: 0.003),
                  CLLocationCoordinate2D(latitude: 0, longitude: -0.003),
                  CLLocationCoordinate2D(latitude: 0, longitude: 0.009)]

    // Act
    let result = RoutePrivacyProbe.mask(points, breaks: [], radius: 200)

    // Assert
    #expect(result.breaks.contains(1))
    #expect(!RoutePrivacyProbe.hasDrawableLine(result.points, breaks: result.breaks))
}

@Test func 作品の削除は対象フォルダ外を拒否する() throws {
    // Arrange
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let image = root.appendingPathComponent("keep.png")
    try Data("fixture".utf8).write(to: image)

    // Act
    let result = Result { try ProbeArtworkDeletion.remove(image, in: root.appendingPathComponent("artworks")) }

    // Assert
    #expect(throws: ProbeArtworkDeletion.DeletionError.self) { try result.get() }
    #expect(FileManager.default.fileExists(atPath: image.path))
}

@Test func 作品フォルダの準備は既存画像を残してバックアップ対象外にする() throws {
    // Arrange
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let image = directory.appendingPathComponent("existing.png")
    try Data("fixture".utf8).write(to: image)

    // Act
    try ProbeArtworkLibrary.prepareDirectory(directory)

    // Assert
    #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(try Data(contentsOf: image) == Data("fixture".utf8))
}

private func 位置(_ longitude: Double, 秒: TimeInterval, 精度: Double = 5) -> CLLocation {
    CLLocation(coordinate: CLLocationCoordinate2D(latitude: 0, longitude: longitude),
               altitude: 0, horizontalAccuracy: 精度, verticalAccuracy: 5,
               timestamp: Date(timeIntervalSince1970: 秒))
}

@Test func 通常の移動は分断せず順序を保持する() {
    // Arrange
    let locations = [位置(0, 秒: 0), 位置(0.0001, 秒: 10), 位置(0.0002, 秒: 20)]

    // Act
    let result = RouteGapProbe.analyze(locations)

    // Assert
    #expect(result.points.map(\.longitude) == [0, 0.0001, 0.0002])
    #expect(result.breakIndices.isEmpty)
}

@Test func 精度が無効な点を除き前後を結ばない() {
    // Arrange
    let locations = [位置(0, 秒: 0), 位置(0.0001, 秒: 10, 精度: -1), 位置(0.0002, 秒: 20)]

    // Act
    let result = RouteGapProbe.analyze(locations)

    // Assert
    #expect(result.points.map(\.longitude) == [0, 0.0002])
    #expect(result.breakIndices == [1])
}

@Test func 同時刻や逆順の点はそれぞれ分断する() {
    // Arrange
    let locations = [位置(0, 秒: 10), 位置(0.0001, 秒: 10), 位置(0.0002, 秒: 9)]

    // Act
    let result = RouteGapProbe.analyze(locations)

    // Assert
    #expect(result.points.count == 3)
    #expect(result.breakIndices == [1, 2])
}

@Test func 短時間の大きな移動を分断する() {
    // Arrange
    let locations = [位置(0, 秒: 0), 位置(0.002, 秒: 10)]

    // Act
    let result = RouteGapProbe.analyze(locations)

    // Assert
    #expect(result.points.count == 2)
    #expect(result.breakIndices == [1])
}

@Test func 長時間の間隔は仮の閾値を超えた場合だけ分断する() {
    // Arrange
    let start = 位置(0, 秒: 0)
    let boundary = 位置(0.0006, 秒: 120)
    let beyond = 位置(0.0006, 秒: 121)

    // Act
    let atBoundary = RouteGapProbe.analyze([start, boundary])
    let afterBoundary = RouteGapProbe.analyze([start, beyond])

    // Assert
    #expect(atBoundary.breakIndices.isEmpty)
    #expect(afterBoundary.breakIndices == [1])
}

@Test func 破損画像だけを削除すると正常画像が残る() throws {
    // Arrange
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let broken = directory.appendingPathComponent("broken.png")
    let good = directory.appendingPathComponent("good.png")
    let goodData = try #require(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    }.pngData())
    try Data("broken".utf8).write(to: broken)
    try goodData.write(to: good)

    // Act
    try ProbeArtworkDeletion.remove(broken, in: directory)

    // Assert
    #expect(!FileManager.default.fileExists(atPath: broken.path))
    #expect(try Data(contentsOf: good) == goodData)
    #expect(ProbeArtworkLibrary.thumbnail(at: good) != nil)
}

@Test func 存在しない画像の削除は失敗を返す() throws {
    // Arrange
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let missing = directory.appendingPathComponent("missing.png")

    // Act
    let result = Result { try ProbeArtworkDeletion.remove(missing, in: directory) }

    // Assert
    #expect(throws: (any Error).self) { try result.get() }
}

@Test func 作品は新しい順に並び破損画像も一覧に残る() throws {
    // Arrange
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let old = directory.appendingPathComponent("old.png")
    let broken = directory.appendingPathComponent("broken.png")
    let ignored = directory.appendingPathComponent("other.txt")
    for url in [old, broken, ignored] { try Data("fixture".utf8).write(to: url) }
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: old.path)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 200)], ofItemAtPath: broken.path)

    // Act
    let images = try ProbeArtworkLibrary.images(in: directory)

    // Assert
    #expect(images.map(\.lastPathComponent) == ["broken.png", "old.png"])
    #expect(ProbeArtworkLibrary.thumbnail(at: broken) == nil)
}

@Test func 存在しない作品フォルダは空の一覧になる() throws {
    // Arrange
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    // Act
    let images = try ProbeArtworkLibrary.images(in: directory)

    // Assert
    #expect(images.isEmpty)
}

@Test func 同一座標だけのルートは描画可能な線がない() {
    // Arrange
    let point = CLLocationCoordinate2D(latitude: 35, longitude: 139)
    let points = [point, point, point]

    // Act
    let result = RoutePrivacyProbe.hasDrawableLine(points, breaks: [])

    // Assert
    #expect(!result)
}

@Test func 分断された異なる座標は線として扱わない() {
    // Arrange
    let points = [CLLocationCoordinate2D(latitude: 35, longitude: 139),
                  CLLocationCoordinate2D(latitude: 35, longitude: 139.01)]

    // Act
    let separated = RoutePrivacyProbe.hasDrawableLine(points, breaks: [1])
    let connected = RoutePrivacyProbe.hasDrawableLine(points, breaks: [])

    // Assert
    #expect(!separated)
    #expect(connected)
}

@Test func 日付変更線上の同じ地点は線として扱わない() {
    // Arrange
    let east = CLLocationCoordinate2D(latitude: 35, longitude: 180)
    let west = CLLocationCoordinate2D(latitude: 35, longitude: -180)
    let nearby = CLLocationCoordinate2D(latitude: 35, longitude: -179.999)
    let north = CLLocationCoordinate2D(latitude: 35.001, longitude: -180)

    // Act
    let same = RoutePrivacyProbe.hasDrawableLine([east, west], breaks: [])
    let crossed = RoutePrivacyProbe.hasDrawableLine([east, nearby], breaks: [])
    let differentLatitude = RoutePrivacyProbe.hasDrawableLine([east, north], breaks: [])

    // Assert
    #expect(!same)
    #expect(crossed)
    #expect(differentLatitude)
}

@Test func 無効な中間点の前後は結ばれない() {
    // Arrange
    let points = [CLLocationCoordinate2D(latitude: 0, longitude: 0),
                  CLLocationCoordinate2D(latitude: 0, longitude: 0.01),
                  CLLocationCoordinate2D(latitude: 100, longitude: 0),
                  CLLocationCoordinate2D(latitude: 0, longitude: -0.01),
                  CLLocationCoordinate2D(latitude: 0, longitude: 0.03)]

    // Act
    let result = RoutePrivacyProbe.mask(points, breaks: [], radius: 200)

    // Assert
    #expect(result.points.count == 2)
    #expect(result.breaks == [1])
}

@Test func 保護範囲への再侵入後は線を再接続しない() {
    // Arrange
    let points = [0.0, 0.003, 0.004, 0.001, 0.004, 0.005, 0.01].map {
        CLLocationCoordinate2D(latitude: 0, longitude: $0)
    }

    // Act
    let result = RoutePrivacyProbe.mask(points, breaks: [], radius: 200)

    // Assert
    #expect(result.points.map(\.longitude) == [0.003, 0.004, 0.004, 0.005])
    #expect(result.breaks == [2])
}

@Test func 架空の複数区間で保護後の線は元の隣接点だけを結ぶ() {
    // Arrange
    var seed: UInt64 = 0x105
    func nextOffset() -> Double {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Double((seed >> 32) % 10_001) / 1_000_000 - 0.005
    }
    var connectedLines = 0
    var separatedLines = 0

    // Act
    for _ in 0..<40 {
        let points = (0..<40).map { index in
            CLLocationCoordinate2D(latitude: nextOffset() + Double(index) * 0.0000001,
                                   longitude: nextOffset())
        }
        let originalBreaks: Set<Int> = [10, 20, 30]
        let centerIndices = [0, 9, 10, 19, 20, 29, 30, 39]
        for centers in [RoutePrivacyProbe.Centers.overall, .eachSegment] {
            let result = RoutePrivacyProbe.mask(points, breaks: originalBreaks, radius: 200, centers: centers)
            let protectedIndices = centers == .overall ? [0, 39] : centerIndices
            let protected = protectedIndices.map { CLLocation(latitude: points[$0].latitude, longitude: points[$0].longitude) }
            let sourceIndices = result.points.map { point in
                points.firstIndex { $0.latitude == point.latitude && $0.longitude == point.longitude }
            }
            // Assert
            #expect(sourceIndices.allSatisfy { $0 != nil })
            for point in result.points {
                let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
                #expect(protected.allSatisfy { location.distance(from: $0) > 200 })
            }
            separatedLines += result.breaks.count
            guard result.points.count > 1 else { continue }
            for index in 1..<result.points.count where !result.breaks.contains(index) {
                connectedLines += 1
                guard let previous = sourceIndices[index - 1], let current = sourceIndices[index] else {
                    Issue.record("出力点が元のルートにありません")
                    continue
                }
                #expect(current == previous + 1)
                #expect(!originalBreaks.contains(current))
                let a = result.points[index - 1], b = result.points[index]
                for step in 0...20 {
                    let fraction = Double(step) / 20
                    let sample = CLLocation(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                                            longitude: a.longitude + (b.longitude - a.longitude) * fraction)
                    #expect(protected.allSatisfy { sample.distance(from: $0) > 200 })
                }
            }
        }
    }
    #expect(connectedLines > 0)
    #expect(separatedLines > 0)
}


@Test func 絵はがきの距離は正の有限値のみ受け入れる() {
    // Arrange / Act
    let valid = RunPostcardInput.distance("5.2")
    // Assert
    #expect(valid == 5.2)
    #expect(RunPostcardInput.distance("0.01") == 0.01)
    #expect(RunPostcardInput.distance("5,20") == 5.2)
    #expect(RunPostcardInput.distance("0.001") == nil)
    #expect(RunPostcardInput.distance("1.234") == nil)
    #expect(RunPostcardInput.distance("1e2") == nil)
    #expect(RunPostcardInput.distance("") == nil)
    #expect(RunPostcardInput.distance("0") == nil)
    #expect(RunPostcardInput.distance("nan") == nil)
    #expect(RunPostcardInput.distance("-1") == nil)
}

@Test func 絵はがきのタイムは任意で入力した精度だけを表示する() {
    let absent = RunPostcardInput.duration(hours: "", minutes: "", seconds: "")
    let minutes = RunPostcardInput.duration(hours: "", minutes: "45", seconds: "")
    let hours = RunPostcardInput.duration(hours: "1", minutes: "30", seconds: "")
    let exact = RunPostcardInput.duration(hours: "1", minutes: "30", seconds: "00")
    #expect(absent.isValid && absent.label(japanese: true) == nil)
    #expect(minutes.label(japanese: true) == "45分")
    #expect(minutes.label(japanese: false) == "45 min")
    #expect(hours.label(japanese: true) == "1時間30分")
    #expect(hours.label(japanese: false) == "1 hr 30 min")
    #expect(exact.label(japanese: true) == "1:30:00")
    #expect(RunPostcardInput.duration(hours: "", minutes: "", seconds: "30").label(japanese: true) == "0:30")
}

@Test func 絵はがきのタイムは不正値と24時間超を拒否する() {
    for (h, m, s) in [("", "0", ""), ("1", "60", ""), ("", "3", "60"), ("24", "1", ""), ("25", "", ""), ("1a", "2", ""), ("0", "0", "0"), ("", "-1", "")] {
        #expect(!RunPostcardInput.duration(hours: h, minutes: m, seconds: s).isValid)
    }
    #expect(RunPostcardInput.duration(hours: "24", minutes: "", seconds: "").isValid)
}

@Test func 背景の取得失敗や古い写真要求は選択済み背景を上書きしない() {
    var background = RunPostcardBackground()
    let original = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10)).image { _ in UIColor.white.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 20, height: 10)) }
    let first = background.beginPhoto()
    let firstApplied = background.completePhoto(first, image: original)
    #expect(firstApplied)
    let failed = background.beginPhoto()
    let failedApplied = background.completePhoto(failed, image: nil)
    #expect(failedApplied)
    #expect(background.photo === original)
    let stale = background.beginPhoto()
    background.select(.sunset)
    let staleApplied = background.completePhoto(stale, image: original)
    #expect(!staleApplied)
    #expect(background.photo == nil && background.scene == .sunset && !background.isLoading)
    let older = background.beginPhoto()
    let newer = background.beginPhoto()
    let olderApplied = background.completePhoto(older, image: original)
    #expect(!olderApplied)
    #expect(background.isLoading)
    let newerApplied = background.completePhoto(newer, image: original)
    #expect(newerApplied)
    #expect(background.photo === original && !background.isLoading)
}

@Test @MainActor func 絵はがきの合成画像は元写真の位置情報を含まない() throws {
    let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 80)).image { _ in UIColor.white.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 40, height: 80)) }
    let data = NSMutableData()
    let jpeg = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(jpeg, try #require(image.cgImage), [kCGImagePropertyGPSDictionary: [
        kCGImagePropertyGPSLatitude: 35.0, kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: 139.0, kCGImagePropertyGPSLongitudeRef: "E"
    ], kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "private-original-marker"]] as CFDictionary)
    #expect(CGImageDestinationFinalize(jpeg))
    let original = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let originalProperties = try #require(CGImageSourceCopyPropertiesAtIndex(original, 0, nil) as? [CFString: Any])
    #expect(originalProperties[kCGImagePropertyGPSDictionary] != nil)
    let originalExif = originalProperties[kCGImagePropertyExifDictionary] as? [CFString: Any]
    #expect(originalExif?[kCGImagePropertyExifUserComment] as? String == "private-original-marker")
    var background = RunPostcardBackground()
    let id = background.beginPhoto()
    let photoApplied = background.completePhoto(id, image: try #require(RouteArtView.backgroundImage(from: data as Data)))
    #expect(photoApplied)
    let card = RunPostcardCard(background: background, date: Date(), distance: "5 km", duration: nil, note: "", isDemo: false, japanese: true)
    let png = try #require(card.render()?.pngData())
    let result = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let resultProperties = try #require(CGImageSourceCopyPropertiesAtIndex(result, 0, nil) as? [CFString: Any])
    #expect(resultProperties[kCGImagePropertyGPSDictionary] == nil)
    // ImageRenderer/UIImage writes its own technical EXIF (pixel dimensions/color space).
    // The source JPEG's GPS and user comment must not be copied.
    let resultExif = resultProperties[kCGImagePropertyExifDictionary] as? [CFString: Any]
    #expect(resultExif?[kCGImagePropertyExifUserComment] == nil)
    #expect(resultProperties[kCGImagePropertyPixelWidth] as? Int == 1080)
    #expect(resultProperties[kCGImagePropertyPixelHeight] as? Int == 1350)
}

@Test func ホーム用作品は未保存と壊れた最新画像で作例に戻る() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    #expect(ProbeArtworkLibrary.latestThumbnail(in: directory) == nil)
    let first = directory.appendingPathComponent("old.png")
    let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in UIColor.black.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 10, height: 10)) }
    try #require(image.pngData()).write(to: first)
    #expect(ProbeArtworkLibrary.latestThumbnail(in: directory) != nil)
    let invalid = directory.appendingPathComponent("broken.png")
    try Data("not PNG".utf8).write(to: invalid)
    try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(1)], ofItemAtPath: invalid.path)
    #expect(ProbeArtworkLibrary.latestThumbnail(in: directory) == nil)
    try FileManager.default.removeItem(at: invalid)
    #expect(ProbeArtworkLibrary.latestThumbnail(in: directory) != nil)
}

@Test func 絵はがきの一言は24文字までで改行しない() {
    // Arrange / Act
    let limit = String(repeating: "走", count: 24)
    // Assert
    #expect(RunPostcardInput.noteIsValid(""))
    #expect(RunPostcardInput.noteIsValid(limit))
    #expect(!RunPostcardInput.noteIsValid(limit + "る"))
    #expect(!RunPostcardInput.noteIsValid("朝\nラン"))
}
