import Testing
import KIFinderKit

@Test("S-001 Ein leerer Fund ergibt keine Modelle und 0 Byte belegt")
func emptyScanFindsNothing() {
    let result = ScanResult.empty
    #expect(result.models.isEmpty && result.occupiedBytes == 0 && SizeText.format(result.occupiedBytes) == "0 Byte")
}

@Test("S-002 Größen stehen mit normalem Leerzeichen da, wie „42,5 GB“ und „0 Byte“")
func sizesUseOnePlainSpace() {
    #expect(SizeText.format(42_499_999_232) == "42,5 GB")
    #expect(SizeText.format(20_199_998_976) == "20,2 GB")
    #expect(SizeText.format(0) == "0 Byte")
}
