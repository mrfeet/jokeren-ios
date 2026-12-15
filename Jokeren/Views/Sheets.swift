import SwiftUI

struct SetupView: View {
    var onStart: (_ opponents: Int, _ minOpen: Int, _ endScore: Int) -> Void

    @AppStorage("opponents") private var opponents = 2
    @AppStorage("minOpen") private var minOpen = 30
    @AppStorage("endScore") private var endScore = 100

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Speel Jokeren tegen de computer. Leg sets en rijen, gebruik de jokers slim en probeer als eerste al je kaarten kwijt te raken.")
                }
                Section("Instellingen") {
                    Picker("Tegenstanders", selection: $opponents) {
                        ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker("Uitkomen vanaf", selection: $minOpen) {
                        ForEach([30, 40, 51], id: \.self) { Text("\($0) punten").tag($0) }
                    }
                    Picker("Spel eindigt bij", selection: $endScore) {
                        Text("100 strafpunten").tag(100)
                        Text("200 strafpunten").tag(200)
                        Text("1 ronde").tag(0)
                    }
                }
                Section {
                    Button {
                        onStart(opponents, minOpen, endScore)
                    } label: {
                        Text("Start").bold().frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Nieuw spel")
        }
        .presentationDetents([.medium, .large])
    }
}

struct RoundResultView: View {
    let result: RoundResult
    var onContinue: () -> Void

    private var headline: String {
        guard let name = result.winnerName else { return "De kaarten zijn op." }
        return result.humanWon ? "Jij gaat uit!" : "\(name) gaat uit!"
    }

    private var championLine: String {
        let names = result.champions
        if names.count > 1 { return names.joined(separator: " en ") + " winnen het spel!" }
        guard let name = names.first else { return "" }
        return name == "Jij" ? "Jij wint het spel!" : "\(name) wint het spel!"
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(result.gameOver ? "Spel voorbij" : "Ronde voorbij")
                .font(.system(size: 32, weight: .bold, design: .serif))
                .foregroundStyle(Color.gold)
            Text(headline).font(.title3.bold())

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text("Speler").bold()
                    Text("Deze ronde").bold().gridColumnAlignment(.trailing)
                    Text("Totaal").bold().gridColumnAlignment(.trailing)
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

            Button(result.gameOver ? "Nieuw spel" : "Volgende ronde", action: onContinue)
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
        [
            Rule(title: "Kaarten", text: "Twee spellen van 52 kaarten plus 4 jokers (108 kaarten). Iedere speler krijgt 13 kaarten; één kaart gaat open op de aflegstapel."),
            Rule(title: "Je beurt", text: "Pak de bovenste kaart van de stapel óf de bovenste aflegkaart. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken. Daarna mag je kaarten uitleggen en tot slot leg je één kaart af."),
            Rule(title: "Combinaties", text: "Een set: 3 of 4 kaarten van dezelfde waarde in verschillende kleuren. Een rij: minstens 3 opeenvolgende kaarten van dezelfde kleur. De aas telt laag (A-2-3) of hoog (V-H-A), niet rond."),
            Rule(title: "Jokers", text: "Een joker vervangt elke kaart. Elke combinatie bevat minstens twee echte kaarten."),
            Rule(title: "Uitkomen", text: "De eerste keer dat je uitlegt, moeten je combinaties samen minstens \(minOpen) punten waard zijn. Aas 11 (1 in A-2-3), plaatjes 10, overige de kaartwaarde, joker de waarde van de kaart die hij vervangt."),
            Rule(title: "Aanleggen en ruilen", text: "Ben je uitgekomen, dan mag je aanleggen bij alle combinaties op tafel, en een joker ruilen tegen de echte kaart die hij voorstelt: selecteer de kaart en tik op de joker."),
            Rule(title: "Punten", text: "Wie als eerste geen kaarten meer heeft, wint de ronde. De anderen krijgen strafpunten voor hun hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde. Wie aan het eind de minste strafpunten heeft, wint."),
        ]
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
            .navigationTitle("Spelregels")
            .toolbar { Button("Klaar") { dismiss() } }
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
            .navigationTitle("Verloop")
            .toolbar { Button("Klaar") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
