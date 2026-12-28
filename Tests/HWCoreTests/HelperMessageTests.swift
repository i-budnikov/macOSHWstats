import Foundation
import Testing
@testable import HWCore

private let allMessages: [HelperMessage] = [
    .noTemperatureToEnter, .tooHotToEnter(cpu: 82.7, limit: 80), .temperatureLost, .overheated(cpu: 90.4),
    .cooledDown(cpu: 52), .systemTookControl, .slept, .connectionLost, .unknownMode, .connectionClosed,
    .restoreFailed, .noFans, .invalidSpeed, .unreadableKey("F0Mx"), .smcRejected(code: 0x82), .controlFailed,
    .purgeBusy, .purgeFailed, .purgeNotStarted, .unreadableReply,
]

@Test(arguments: allMessages)
func messageSurvivesTheReply(message: HelperMessage) {
    #expect(HelperMessage(reply: message.reply) == message)
}

@Test(arguments: ["", "Очистка не удалась", "{\"somethingNew\":{}}"])
func unreadableReplyIsStillAnError(reply: String) {
    #expect(HelperMessage(reply: Data(reply.utf8)) == .unreadableReply)
}

@Test func controlErrorsBecomeMessages() {
    #expect(FanControlError.message(for: FanControlError.noFans) == .noFans)
    #expect(FanControlError.message(for: FanControlError.invalidValue) == .invalidSpeed)
    #expect(FanControlError.message(for: FanControlError.unreadable("F0Mn")) == .unreadableKey("F0Mn"))
    #expect(FanControlError.message(for: SMCError.result(0x84)) == .smcRejected(code: 0x84))
    #expect(FanControlError.message(for: CocoaError(.featureUnsupported)) == .controlFailed)
}
