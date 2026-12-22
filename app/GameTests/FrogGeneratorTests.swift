import XCTest

/// The phone must make the same Daily Picture and the same Candy Rain waves as the prototype. Data: generator-vectors.json.
final class FrogGeneratorTests: XCTestCase {
    private struct File: Decodable {
        struct RandomValues: Decodable {
            let seed: UInt32
            let values: [Double]
        }
        struct Day: Decodable {
            let day: Int
            let title: String
            let grid: [String]
            let queues: [String]
            let snail: Int?
            let lock: Int?
            let solution: String
        }
        struct Wave: Decodable {
            let seed: Int
            let number: Int
            let title: String
            let grid: [String]
            let queues: [String]
        }
        let random: RandomValues
        let pictureCount: Int
        let days: [Day]
        let waves: [Wave]
    }

    private var file: File!
    private var pictures: [Picture] = []

    override func setUpWithError() throws {
        let bundle = Bundle(for: FrogGeneratorTests.self)
        let json = try XCTUnwrap(bundle.url(forResource: "generator-vectors", withExtension: "json"))
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: json))
        let text = try XCTUnwrap(bundle.url(forResource: "pictures", withExtension: "txt"))
        pictures = Picture.parse(try String(contentsOf: text, encoding: .utf8))
    }

    func testRandomAndPictures() {
        var random = SeededRandom(seed: file.random.seed)
        for value in file.random.values { XCTAssertEqual(random.nextDouble(), value, accuracy: 1e-15) }
        XCTAssertEqual(pictures.count, file.pictureCount)
    }

    func testDailyPictures() {
        for day in file.days {
            let made = PictureGenerator.daily(pictures, day: day.day)
            XCTAssertEqual(made.title, day.title, "day \(day.day)")
            XCTAssertEqual(made.grid, day.grid, "day \(day.day)")
            XCTAssertEqual(made.queues, day.queues, "day \(day.day)")
            XCTAssertEqual(made.snail, day.snail, "day \(day.day)")
            XCTAssertEqual(made.lock, day.lock, "day \(day.day)")
            XCTAssertEqual(made.solution.map { String($0) }.joined(), day.solution, "day \(day.day)")
        }
    }

    func testRainWaves() {
        for wave in file.waves {
            let made = PictureGenerator.wave(pictures, seed: wave.seed, number: wave.number)
            XCTAssertEqual(made.title, wave.title, "wave \(wave.number)")
            XCTAssertEqual(made.grid, wave.grid, "wave \(wave.number)")
            XCTAssertEqual(made.lines.map { $0.map { $0.text }.joined(separator: " ") }, wave.queues, "wave \(wave.number)")
        }
    }

    func testDayNumber() {
        let riga = TimeZone(secondsFromGMT: 2 * 3_600)!
        let lateEvening = Date(timeIntervalSince1970: 20_809 * 86_400 - 3_600)   // 23:00 GMT the day before is 01:00 in Riga
        XCTAssertEqual(PictureGenerator.dayNumber(for: lateEvening, timeZone: riga), 20_809)
    }
}
