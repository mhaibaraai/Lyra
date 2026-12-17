import Testing

@testable import Lyra

@Test func inlineTiming() {
    let lines = LRCParser.parse("[00:02]<00:02.00>One <00:02.50>two<00:03.50>\n[00:05]Next", duration: 10)
    #expect(lines.first?.text == "One two")
    #expect(lines.first?.words.map(\.start) == [2, 2.5])
    #expect(lines.first?.words.map(\.end) == [2.5, 3.5])
}

@Test func translationOnSameTime() {
    let lines = LRCParser.parse("[00:02]Hello\n[00:02]你好\n[00:04]Next", duration: 10)
    #expect(lines.count == 2)
    #expect(lines.first?.translation == "你好")
    #expect(lines.first?.end == 4)
}

@Test func repeatedTimeAndInvalidWords() {
    let lines = LRCParser.parse("[00:01][00:10]A<00:00.1>B\n[00:15]", duration: 16)
    #expect(lines.map(\.text) == ["AB", "AB", ""])
    #expect(lines.allSatisfy { $0.words.count == 1 })
}
