import XCTest
@testable import MIHENCore

final class QadaCertaintyTests: XCTestCase {
    func testCertaintyIsOptionalSurvivesBackupsAndIsRemovedWithItsRecord() throws {
        let engine = PlanningEngine(timeZone: TimeZone(identifier: "Europe/Istanbul")!)
        var data = BackupDocument.fresh()
        let debt = DomainActivityRecord(id: "debt", domainID: "spiritual", kind: "qadaDebt", amount: 10, unit: "fajr")
        let done = DomainActivityRecord(id: "done", domainID: "spiritual", kind: "qadaDone", amount: 2, unit: "fajr")
        data.activities = [debt, done]
        XCTAssertEqual(data.qadaCertainty(debt.id), "unspecified")
        try data.setQadaCertainty(debt.id, value: "estimated")
        try BackupCodec.validate(data)
        XCTAssertEqual(try BackupCodec.decode(BackupCodec.encode(data)).qadaCertainty(debt.id), "estimated")
        XCTAssertEqual(try BackupCodec.importCSV(BackupCodec.exportCSV(data)).qadaCertainty(debt.id), "estimated")
        XCTAssertTrue(data.scopedReport(areas: ["health"], includeNotes: false).options.isEmpty)
        try data.setQadaCertainty(debt.id, value: "exact")
        XCTAssertEqual(data.qadaCertainty(debt.id), "exact")
        try data.setQadaCertainty(debt.id, value: "unspecified")
        XCTAssertEqual(data.qadaCertainty(debt.id), "unspecified")
        try data.setQadaCertainty(debt.id, value: "estimated")
        XCTAssertThrowsError(try data.setQadaCertainty(done.id, value: "exact"))
        XCTAssertThrowsError(try data.setQadaCertainty(debt.id, value: "unknown"))
        data.activities.removeAll { $0.id == debt.id || $0.id == done.id }
        try data.reconcileSources(engine: engine)
        XCTAssertTrue(data.options.isEmpty)
        try BackupCodec.validate(data)
    }
}
