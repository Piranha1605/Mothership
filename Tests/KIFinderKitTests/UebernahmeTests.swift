import Testing
@testable import KIFinderKit

/// S-043: KIFinders Regeln laufen im Paket von Mothership; ihre eigenen 137 Prüfungen liegen daneben.
@Test("S-043 KIFinderKit ist im Paket von Mothership und rechnet wie in KIFinder")
func kiFinderKitIstDa() {
    #expect(SizeText.format(42_500_000_000) == "42,5 GB")
}
