import CupcakeModels

enum InstrumentBookingAccess {
    static func canBook(
        _ instrument: CachedInstrument,
        isStaff: Bool,
        userID: Int64?,
        bookableInstrumentIDs: Set<Int64>?
    ) -> Bool {
        guard !instrument.isMissing else { return false }
        if isStaff { return true }
        guard instrument.enabled, instrument.acceptsBookings else { return false }
        if let userID, instrument.ownerServerID == userID { return true }
        guard let bookableInstrumentIDs else { return true }
        return bookableInstrumentIDs.contains(instrument.serverID)
    }
}
