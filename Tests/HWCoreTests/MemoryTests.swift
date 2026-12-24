import Testing
@testable import HWCore

@Test func memoryPageArithmetic() {
    let bytes = memoryBytes(internalPages: 100, purgeable: 10, wired: 20, compressor: 5, external: 30, pageSize: 16384)
    #expect(bytes.used == 115 * 16384)
    #expect(bytes.cached == 40 * 16384)
}

@Test func morePurgeableThanInternalDoesNotUnderflow() {
    let bytes = memoryBytes(internalPages: 5, purgeable: 10, wired: 20, compressor: 5, external: 0, pageSize: 1)
    #expect(bytes.used == 25)
    #expect(bytes.cached == 10)
}
