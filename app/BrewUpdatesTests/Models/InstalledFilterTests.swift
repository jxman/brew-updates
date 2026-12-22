import Foundation
import Testing

@Suite("Installed filters")
struct InstalledFilterTests {
    private let packages = (try? InstalledPackage.parseBrewInfo(Data(Fixtures.brewInfoJSON.utf8))) ?? []

    @Test func allMatchesEverything() {
        #expect(!packages.isEmpty)
        #expect(packages.allSatisfy(InstalledStatusFilter.all.matches))
        #expect(packages.allSatisfy(InstalledKindFilter.all.matches))
    }

    @Test func requestedAndDependenciesSplitThePackages() {
        let counts = InstalledStatusFilter.counts(in: packages)
        #expect(counts[.requested, default: 0] + counts[.dependencies, default: 0] == packages.count)
    }

    @Test func outdatedCountMatchesTheFlag() {
        let counts = InstalledStatusFilter.counts(in: packages)
        #expect(counts[.outdated] == packages.filter(\.isOutdated).count)
    }

    @Test func kindFilterSeparatesFormulaeFromCasks() {
        let formulae = packages.filter(InstalledKindFilter.formulae.matches)
        let casks = packages.filter(InstalledKindFilter.casks.matches)
        #expect(formulae.count + casks.count == packages.count)
        #expect(formulae.allSatisfy { $0.kind == .formula })
    }
}
