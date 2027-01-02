import XCTest
@testable import Spark

final class PostTests: XCTestCase {

    func testDecodeValidPost() throws {
        let json = """
        {"id":"abc","title":"Test","content":"Body","category":"Tech","score":5,"author":{"username":"josh"},"createdAt":"2026-03-01T12:00:00.000Z"}
        """.data(using: .utf8)!
        let post = try JSONDecoder().decode(Post.self, from: json)
        XCTAssertEqual(post.id, "abc")
        XCTAssertEqual(post.title, "Test")
        XCTAssertEqual(post.score, 5)
        XCTAssertEqual(post.author?.username, "josh")
    }

    func testDecodePostMissingOptionals() throws {
        let json = """
        {"id":"abc","title":"T","content":"C","category":"X","score":0}
        """.data(using: .utf8)!
        let post = try JSONDecoder().decode(Post.self, from: json)
        XCTAssertNil(post.author)
        XCTAssertNil(post.createdAt)
    }

    func testDecodeMalformedThrows() {
        let json = """
        {"id":"abc","title":123}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try JSONDecoder().decode(Post.self, from: json))
    }

    func testPostIdentifiable() throws {
        let json = """
        {"id":"u1","title":"T","content":"C","category":"X","score":0}
        """.data(using: .utf8)!
        XCTAssertEqual(try JSONDecoder().decode(Post.self, from: json).id, "u1")
    }

    func testPostHashable() throws {
        let json = """
        {"id":"u1","title":"T","content":"C","category":"X","score":0}
        """.data(using: .utf8)!
        let a = try JSONDecoder().decode(Post.self, from: json)
        let b = try JSONDecoder().decode(Post.self, from: json)
        XCTAssertEqual(a, b)
    }

    func testDecodeExtraFieldsIgnored() throws {
        let json = """
        {"id":"u1","title":"T","content":"C","category":"X","score":0,"extra":"ignored"}
        """.data(using: .utf8)!
        XCTAssertEqual(try JSONDecoder().decode(Post.self, from: json).id, "u1")
    }

    func testDecodeNegativeScore() throws {
        let json = """
        {"id":"u1","title":"T","content":"C","category":"X","score":-5}
        """.data(using: .utf8)!
        XCTAssertEqual(try JSONDecoder().decode(Post.self, from: json).score, -5)
    }

    func testDecodeEmptyStrings() throws {
        let json = """
        {"id":"","title":"","content":"","category":"","score":0}
        """.data(using: .utf8)!
        let post = try JSONDecoder().decode(Post.self, from: json)
        XCTAssertEqual(post.id, "")
    }
}

/// What a built app may save, and what it may not.
final class BuiltAppTests: XCTestCase {
    private let one = BuiltPage(html: "", share: "testversion1", root: "testversion1")
    private let two = BuiltPage(html: "", share: "testversion2", root: "testversion1")

    override func tearDown() {
        for name in ["version-testversion1", "version-testversion2", "app-testversion1"] {
            try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: "BuiltApps/\(name).json"))
        }
    }

    func testANewVersionCannotSpoilTheOldOnesData() throws {
        try BuiltData.write("{\"n\":1}", one)
        try BuiltData.carry(from: one, to: "testversion2")
        XCTAssertEqual(BuiltData.read(two), "{\"n\":1}")
        try BuiltData.write("garbled", two)
        XCTAssertEqual(BuiltData.read(one), "{\"n\":1}")
    }

    func testAKeyThatIsNotOursNeverBecomesAFile() throws {
        let odd = BuiltPage(html: "", share: "../../etc/pw", root: "../../etc/pw")
        try BuiltData.write("x", odd)
        XCTAssertNil(BuiltData.read(odd))
    }

    func testOnlyARealPDFIsOffered() {
        XCTAssertNil(PDFFile(base64: Data("<html>".utf8).base64EncodedString(), name: "a"))
        XCTAssertEqual(PDFFile(base64: Data("%PDF-1.4".utf8).base64EncodedString(), name: "../my report")?.name, "myreport")
    }
}
