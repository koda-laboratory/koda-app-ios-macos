import Testing

@testable import Koda

@Suite("SyncStatus failure presentation")
struct SyncStatusTests {
    @Test("A status without an error has not failed")
    func noErrorIsNotAFailure() {
        #expect(!SyncStatus.initial.lastSyncFailed)
    }

    @Test("Server and storage errors count as a failed sync", arguments: [KodaErrorType.server, .storage])
    func errorsAreFailures(type: KodaErrorType) {
        var status = SyncStatus.initial
        status.lastErrorType = type
        #expect(status.lastSyncFailed)
    }

    @Test(
        "Offline and cancelled syncs are not shown as failures",
        arguments: [KodaErrorType.noInternet, .apiRequestCancelled]
    )
    func offlineAndCancelledAreNotFailures(type: KodaErrorType) {
        var status = SyncStatus.initial
        status.lastErrorType = type
        #expect(!status.lastSyncFailed)
    }
}
