import XCTest
@testable import ASMRer

final class SubtitleTests: XCTestCase {
    func testVTTAndSRTAndLRC() {
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:03.500
        你好

        00:00:04.000 --> 00:00:06.000
        世界
        """
        let vttCues = SubtitleParser.parse(vtt, format: "vtt")
        XCTAssertEqual(vttCues.count, 2)
        XCTAssertEqual(vttCues[0].text, "你好")
        XCTAssertEqual(vttCues[0].start, 1, accuracy: 0.001)
        XCTAssertEqual(vttCues[0].end, 3.5, accuracy: 0.001)

        let srt = """
        1
        00:00:02,000 --> 00:00:04,000
        第一句

        2
        00:00:05,000 --> 00:00:07,000
        第二句
        """
        let srtCues = SubtitleParser.parse(srt, format: "srt")
        XCTAssertEqual(srtCues.map(\.text), ["第一句", "第二句"])
        XCTAssertEqual(srtCues[1].start, 5, accuracy: 0.001)

        let lrc = """
        [00:01.00]第一行
        [00:03.50]第二行
        """
        let lrcCues = SubtitleParser.parse(lrc, format: "lrc")
        XCTAssertEqual(lrcCues.count, 2)
        XCTAssertEqual(lrcCues[1].start, 3.5, accuracy: 0.001)
    }

    func testIndexLookup() {
        let cues = [
            SubtitleCue(id: 0, start: 0, end: 2, text: "a"),
            SubtitleCue(id: 1, start: 4, end: 6, text: "b"),
        ]
        XCTAssertEqual(SubtitleParser.index(at: 1, in: cues), 0)
        XCTAssertEqual(SubtitleParser.index(at: 5, in: cues), 1)
        XCTAssertNil(SubtitleParser.index(at: 3, in: cues))
        XCTAssertEqual(SubtitleParser.waiting(at: 3, in: cues), 1)
    }

    func testShiftJISDecoding() throws {
        // "こんにちは" in Shift-JIS.
        let data = Data([0x82, 0xB1, 0x82, 0xF1, 0x82, 0xC9, 0x82, 0xBF, 0x82, 0xCD])
        XCTAssertEqual(TextEncoding.decode(data), "こんにちは")
        XCTAssertEqual(TextEncoding.decode(Data("plain utf8".utf8)), "plain utf8")
    }

    func testLegacyEncodingDetection() {
        func encode(_ text: String, _ encoding: CFStringEncodings) -> Data {
            let value = String.Encoding(
                rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
            return text.data(using: value)!
        }

        // Chinese subtitles in GB18030: blindly trying Shift_JIS first
        // produced half-width katakana mojibake.
        let chinese = "你好，世界。这是一段中文字幕测试，用来验证编码识别。"
        XCTAssertEqual(TextEncoding.decode(encode(chinese, .GB_18030_2000)), chinese)

        // Korean subtitles in EUC-KR.
        let korean = "안녕하세요. 이것은 자막 인코딩 테스트입니다."
        XCTAssertEqual(TextEncoding.decode(encode(korean, .EUC_KR)), korean)

        // ISO-2022-JP escape sequence around "あ".
        let iso2022jp = Data([0x1B, 0x24, 0x42, 0x24, 0x22, 0x1B, 0x28, 0x42])
        XCTAssertEqual(TextEncoding.decode(iso2022jp), "あ")

        // UTF-16LE with a BOM.
        let utf16 = Data([0xFF, 0xFE, 0x57, 0x5B, 0x55, 0x5E])
        XCTAssertEqual(TextEncoding.decode(utf16), "字幕")
    }
}
