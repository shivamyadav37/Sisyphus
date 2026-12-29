import CoreImage
import Testing
@testable import Sisyphus

struct ReadingThemeTests {
    @Test func themeNamesAndPresetsAreAvailable() {
        #expect(ReadingTheme.allCases.count == 7)
        #expect(ReadingTheme.allCases.map(\.name).contains("Sepia"))
        #expect(ReadingTheme.allCases.map(\.name).contains("Solarized"))
        #expect(ReadingTheme.allCases.map(\.name).contains("Midnight"))
        #expect(ReadingTheme.allCases.map(\.name).contains("High Contrast"))
        #expect(ReadingTheme.allCases.map(\.name).contains("Custom"))
    }

    @Test func pdfFilterMapsPaperAndInkToContrastingColors() throws {
        let dark = ReadingTheme.dark.pdfFilter()
        let parchment = ReadingTheme.parchment.pdfFilter()
        let bias = try #require(dark.value(forKey: "inputBiasVector") as? CIVector)
        for (i, key) in ["inputRVector", "inputGVector", "inputBVector"].enumerated() {
            let darkRow = try #require(dark.value(forKey: key) as? CIVector)
            let lightRow = try #require(parchment.value(forKey: key) as? CIVector)
            let white = darkRow.x + darkRow.y + darkRow.z + bias.value(at: i)
            #expect(white < 0.12)
            #expect(bias.value(at: i) > 0.75)
            #expect(lightRow.value(at: i) > 0.8 && lightRow.value(at: i) < 1)
        }
    }

    // Some headless environments return untouched buffers even for an unfiltered white pixel.
    static var canRender: Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.useSoftwareRenderer: true]).render(CIImage(color: .white), toBitmap: &pixel,
            rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return pixel == [255, 255, 255, 255]
    }

    @Test(.enabled(if: canRender)) func pdfPaperAndInkChangeWithTheme() throws {
        let context = CIContext(options: [.useSoftwareRenderer: true, .workingColorSpace: NSNull()])
        func pixel(_ color: CIColor, theme: ReadingTheme) throws -> [UInt8] {
            let filter = theme.pdfFilter()
            filter.setValue(CIImage(color: color), forKey: kCIInputImageKey)
            let image = try #require(filter.outputImage)
            var bytes = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &bytes, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: nil)
            return bytes
        }
        let darkPaper = try pixel(.white, theme: .dark)
        let darkInk = try pixel(.black, theme: .dark)
        let parchment = try pixel(.white, theme: .parchment)
        #expect(darkPaper[3] == 255)
        #expect(darkPaper.prefix(3).allSatisfy { $0 < 55 })
        #expect(darkInk.prefix(3).allSatisfy { $0 > 180 })
        #expect(parchment[0] > parchment[2] && parchment[0] < 255)
    }
}
