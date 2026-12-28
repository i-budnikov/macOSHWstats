import Testing
@testable import HWCore

@Test(arguments: [
    (nil, LanguageChoice.system), ([], .system), (["ru"], .russian), (["ru-RU", "en-US"], .russian),
    (["en-GB"], .english), (["de"], nil),
] as [([String]?, LanguageChoice?)])
func storedLanguagesBecomeAChoice(stored: [String]?, choice: LanguageChoice?) {
    #expect(LanguageChoice(stored: stored) == choice)
}

@Test(arguments: [LanguageChoice.system, .english, .russian])
func choiceReadsBackAsStored(choice: LanguageChoice) {
    #expect(LanguageChoice(stored: choice.stored) == choice)
}
