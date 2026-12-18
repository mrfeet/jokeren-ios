import SwiftUI

struct SetupView: View {
    var onStart: (GameSetup) -> Void

    // Tegenstanders en moeilijkheid kies je hier; de overige opties staan in `GameOptionsForm` (Regels).
    @AppStorage(OptionKey.opponents) private var opponents = 2
    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue

    private var setup: GameSetup {
        GameSetup(opponents: opponents, minOpen: minOpen, endScore: endScore,
                  difficulty: Difficulty(rawValue: difficulty) ?? .standard)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(L.setupIntro)
                }
                Section {
                    Picker(L.opponents, selection: $opponents) {
                        ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker(L.difficulty, selection: $difficulty) {
                        ForEach(Difficulty.allCases) { Text(L.difficultyName($0)).tag($0.rawValue) }
                    }
                    NavigationLink {
                        Form { GameOptionsForm() }
                            .navigationTitle(L.ruleSet)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(L.ruleSet, systemImage: "gearshape")
                            Text(L.optionsSummary(setup))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button {
                        onStart(setup)
                    } label: {
                        Text(L.start).bold().frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(L.newGame)
        }
        .presentationDetents([.medium, .large])
    }
}

struct RoundResultView: View {
    let result: RoundResult
    var onContinue: () -> Void

    private var headline: String {
        guard let name = result.winnerName else { return L.outOfCards }
        return L.wentOut(name, human: result.humanWon)
    }

    private var championLine: String {
        L.winsGame(result.champions, humanAlone: result.humanSoleChampion)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(result.gameOver ? L.gameOver : L.roundOver)
                .font(.system(size: 32, weight: .bold, design: .serif))
                .foregroundStyle(Color.gold)
            Text(headline).font(.title3.bold())

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text(L.player).bold()
                    Text(L.thisRound).bold().gridColumnAlignment(.trailing)
                    Text(L.total).bold().gridColumnAlignment(.trailing)
                }
                Divider().overlay(Color.white.opacity(0.4))
                ForEach(result.rows) { row in
                    GridRow {
                        Text(row.name)
                        Text("\(row.points)")
                        Text("\(row.total)")
                    }
                }
            }

            if result.gameOver {
                Text(championLine).font(.title2.bold()).foregroundStyle(Color.gold)
            }

            Button(result.gameOver ? L.newGame : L.nextRound, action: onContinue)
                .buttonStyle(PillButton(primary: true))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.feltDark)
        .foregroundStyle(.white)
        .presentationDetents([.medium, .large])
    }
}

struct RulesView: View {
    let minOpen: Int
    @Environment(\.dismiss) private var dismiss

    private struct Rule: Identifiable {
        let title: String
        let text: String
        var id: String { title }
    }

    private var rules: [Rule] {
        L.rules(minOpen: minOpen).map { Rule(title: $0.title, text: $0.text) }
    }

    var body: some View {
        NavigationStack {
            List(rules) { rule in
                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.title).font(.headline)
                    Text(rule.text)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle(L.rulesTitle)
            .toolbar { Button(L.done) { dismiss() } }
        }
    }
}

struct LogView: View {
    let entries: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(entries.enumerated()), id: \.offset) { item in
                Text(item.element)
            }
            .navigationTitle(L.history)
            .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
