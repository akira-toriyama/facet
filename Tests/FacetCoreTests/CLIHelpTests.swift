import Foundation
import Testing
import Palette
@testable import FacetCore

/// `facet --help` against the code it describes (t-z4p5). The `--theme`
/// row was a hand-typed list that drifted from sill's catalog: it named a
/// retired theme the CLI rejects with exit 2 and hid 23 it accepts. These
/// read the printed text, not the helper alone, so a row typed back in by
/// hand fails here.
struct CLIHelpTests {

    /// The lines of the `--theme NAME` row: the command line plus every
    /// following line indented to the description column.
    private func themeRow() -> [String] {
        let lines = CLIHelp.text.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("  facet --theme NAME ") })
        else { return [] }
        let indent = String(repeating: " ", count: CLIHelp.descriptionColumn)
        let rest = lines[(start + 1)...].prefix { $0.hasPrefix(indent) }
        return [lines[start]] + rest
    }

    @Test func themeRowListsExactlyTheNamesTheCLIAccepts() throws {
        let row = themeRow()
        try #require(!row.isEmpty, "no `facet --theme NAME` row in --help")
        // The list lines sit two spaces in from the description column.
        let listIndent = String(repeating: " ", count: CLIHelp.descriptionColumn + 2)
        let listed = row.filter { $0.hasPrefix(listIndent) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
            .components(separatedBy: ", ")
        let offersRandom = row.contains { $0.contains(#"or "random""#) }

        // Same list, same order, as `canonicalTheme` validates against.
        #expect(listed + (offersRandom ? ["random"] : []) == canonicalThemeNames)
        #expect(row.contains { $0.contains("one of these \(listed.count) themes:") })
    }

    @Test func helpNamesNoRetiredTheme() {
        for tomb in retiredThemeNames {
            #expect(!CLIHelp.text.contains(tomb.name),
                    "--help names \(tomb.name), retired in \(tomb.retiredIn)")
        }
    }

    @Test func everyHelpLineFitsAnEightyColumnTerminal() {
        for line in CLIHelp.text.split(separator: "\n") {
            #expect(line.count <= 80, "\(line.count) columns: \(line)")
        }
    }

    @Test func wrapBreaksOnlyBetweenItems() {
        let lines = CLIHelp.wrap(["aurora-flux", "neon-noir", "shades-of-purple", "tron"],
                                 width: 24)
        #expect(lines == ["aurora-flux, neon-noir,", "shades-of-purple, tron"])
    }

    @Test func wrapGivesAnOverlongItemItsOwnLine() {
        let lines = CLIHelp.wrap(["ab", "a-very-long-theme-name", "cd"], width: 8)
        #expect(lines == ["ab,", "a-very-long-theme-name,", "cd"])
    }

    @Test func wrapOfNothingIsNoLines() {
        #expect(CLIHelp.wrap([], width: 40).isEmpty)
    }
}
