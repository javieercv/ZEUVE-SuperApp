import XCTest
@testable import UniversalConverterModule

final class SafePathTests: XCTestCase {
    private var root: URL!
    private let manager = FileManager.default
    override func setUpWithError() throws {
        root = manager.temporaryDirectory.appendingPathComponent("zeuve-safe-\(UUID())")
        for name in ["real", "fuera"] { try manager.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true) }
        try manager.createSymbolicLink(at: root.appendingPathComponent("enlace"), withDestinationURL: root.appendingPathComponent("real"))
    }
    override func tearDownWithError() throws { try manager.removeItem(at: root) }

    func testOutputFolderMayBeASymbolicLink() throws {
        let link = root.appendingPathComponent("enlace")
        for name in ["nuevo.txt", "sub/carpeta/nuevo.txt"] {
            XCTAssertTrue(ConverterSafePath.isInside(link.appendingPathComponent(name), root: link))
            XCTAssertTrue(ConverterSafePath.isInside(root.appendingPathComponent("real/\(name)"), root: link))
        }
        XCTAssertFalse(ConverterSafePath.isInside(root.appendingPathComponent("fuera/nuevo.txt"), root: link))
        XCTAssertFalse(ConverterSafePath.isInside(root.appendingPathComponent("real-otra/nuevo.txt"), root: link))

        let source = root.appendingPathComponent("origen.txt")
        try Data("hola".utf8).write(to: source)
        let published = try XCTUnwrap(ConverterOutputPublisher().publish(source: source, relativePath: "sub/salida.txt", to: link, policy: .renameAutomatically))
        XCTAssertEqual(published.lastPathComponent, "salida.txt")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("real/sub/salida.txt"), encoding: .utf8), "hola")
    }

    func testInnerLinksCannotLeaveTheOutputFolder() throws {
        let real = root.appendingPathComponent("real")
        try manager.createSymbolicLink(at: real.appendingPathComponent("escape"), withDestinationURL: root.appendingPathComponent("fuera"))
        try manager.createSymbolicLink(at: real.appendingPathComponent("roto"), withDestinationURL: root.appendingPathComponent("no-existe"))
        let source = root.appendingPathComponent("origen.txt")
        try Data("hola".utf8).write(to: source)
        for base in ["real", "enlace"] {
            for name in ["escape/nuevo.txt", "roto", "roto/nuevo.txt"] {
                let output = root.appendingPathComponent(base)
                XCTAssertFalse(ConverterSafePath.isInside(output.appendingPathComponent(name), root: output), "\(base)/\(name)")
                XCTAssertThrowsError(try ConverterOutputPublisher().publish(source: source, relativePath: name, to: output, policy: .renameAutomatically))
            }
        }
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: root.appendingPathComponent("fuera").path), [])
    }
}
