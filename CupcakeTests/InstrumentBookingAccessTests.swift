@testable import Cupcake
import CupcakeModels
import Foundation
import Testing

struct InstrumentBookingAccessTests {
    private func instrument(enabled: Bool = true, acceptsBookings: Bool = true, owner: Int64? = 1) -> CachedInstrument {
        CachedInstrument(
            serverID: 7,
            instrumentName: "Orbitrap",
            enabled: enabled,
            acceptsBookings: acceptsBookings,
            allowOverlappingBookings: false,
            maintenanceOverdue: false,
            ownerServerID: owner
        )
    }

    @Test
    func aUserWithoutABookingPermissionCannotBook() {
        #expect(!InstrumentBookingAccess.canBook(instrument(), isStaff: false, userID: 62, bookableInstrumentIDs: []))
    }

    @Test
    func aUserWithABookingPermissionCanBook() {
        #expect(InstrumentBookingAccess.canBook(instrument(), isStaff: false, userID: 62, bookableInstrumentIDs: [7]))
    }

    @Test
    func theOwnerCanBookWithoutAPermissionRow() {
        #expect(InstrumentBookingAccess.canBook(instrument(owner: 62), isStaff: false, userID: 62, bookableInstrumentIDs: []))
    }

    @Test
    func disabledOrClosedInstrumentsAreOnlyForStaff() {
        #expect(!InstrumentBookingAccess.canBook(instrument(enabled: false), isStaff: false, userID: 62, bookableInstrumentIDs: [7]))
        #expect(!InstrumentBookingAccess.canBook(instrument(acceptsBookings: false), isStaff: false, userID: 62, bookableInstrumentIDs: [7]))
        #expect(InstrumentBookingAccess.canBook(instrument(enabled: false), isStaff: true, userID: 62, bookableInstrumentIDs: []))
    }

    @Test
    func unknownPermissionsStillAllowBookingOffline() {
        #expect(InstrumentBookingAccess.canBook(instrument(), isStaff: false, userID: 62, bookableInstrumentIDs: nil))
    }
}
