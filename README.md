# Jokeren voor iOS

Het kaartspel Jokeren als SwiftUI-app voor iPhone en iPad. Je speelt tegen 1 tot 3 computertegenstanders.

## Talen

De app is in het Nederlands en het Engels. Je kiest de taal in de Instellingen-app: **Instellingen → Jokeren → Taal**, of via de knop *Taal wijzigen in Instellingen* bij *Nieuw spel*.

- **Automatisch** (standaard): Nederlands als de eerste voorkeurstaal van het toestel Nederlands is (`nl`, `nl-NL`, `nl-BE`), anders Engels.
- **Nederlands** of **English**: altijd die taal.

Kom je terug in de app, dan wisselt hij direct van taal, ook midden in een spel. In het Nederlands heten de plaatjes B, V en H, in het Engels J, Q en K. Alle teksten staan in `Jokeren/Strings.swift`; de instelling staat in `Jokeren/Settings.bundle`.

## Moeilijkheidsgraad

Bij *Nieuw spel* kies je onder *Moeilijkheid* hoe sterk de computertegenstanders spelen. De keuze wordt onthouden.

- **Makkelijk**: pakt nooit van de aflegstapel, legt een willekeurige kaart af, ruilt geen jokers en legt per beurt hooguit één kaart aan.
- **Normaal** (standaard): de gewone computer.
- **Moeilijk**: zoekt bij het uitkomen de beste verdeling van zijn hele hand in combinaties, en gooit eerst zijn dure kaarten weg zodra een tegenstander nog vijf kaarten of minder heeft.

## Achterkant van de kaarten

Bij *Nieuw spel* kies je onder *Achterkant van de kaarten* uit acht ontwerpen: Bordeaux (standaard), Ruitjes, Jokerster, Zuurstok, Stippen, Art deco, Golven en Sterrennacht. De keuze wordt onthouden en geldt meteen voor de stapel en de kaarten van de tegenstanders.

## Openen en draaien

1. Open `Jokeren.xcodeproj` in **Xcode 16 of nieuwer**.
2. Kies een simulator (bijvoorbeeld iPhone 16) en druk op ▶︎ (Cmd+R).
3. Wil je het spel op je eigen toestel spelen? Zet dan je Team ID in een lokaal configuratiebestand (zie hieronder).

De app heeft iOS 17 of nieuwer nodig.

## Ondertekenen: je Team ID

Het Team ID staat niet in het projectbestand, maar in `Config/Local.xcconfig`. Dat bestand staat in `.gitignore`, zodat iedereen zijn eigen team kan gebruiken zonder dat het projectbestand verandert.

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Zet daarna je eigen Team ID in `Config/Local.xcconfig` en open het project opnieuw in Xcode. Zonder dit bestand bouwt de app nog steeds voor de simulator.

Kies het team **niet** in Xcode bij *Signing & Capabilities*: Xcode zet het dan weer in het projectbestand. Gebeurt dat toch, verwijder dan de regels `DEVELOPMENT_TEAM = ...` uit `Jokeren.xcodeproj/project.pbxproj` voordat je commit.

## Een ronde naspelen (alleen debug-builds)

In een debug-build (gewoon starten vanuit Xcode) staat onder de titelbalk de code van de huidige ronde, bijvoorbeeld `K7F2QX-3-1`. Tik erop om hem te kopiëren. Vul je die code in bij *Nieuw spel*, dan begint het spel met dezelfde handen, dezelfde stapel en dezelfde beginner. De delen van de code:

- `K7F2QX`: de seed waarmee geschud is.
- `3`: het aantal spelers. Dit gaat voor het gekozen aantal tegenstanders.
- `1`: wie begint (1 = jij, 2 = Anna, 3 = Bram, 4 = Cor).

De spelregels, de moeilijkheid en de stand zitten niet in de code. Kies je die hetzelfde en speel je dezelfde zetten, dan verloopt ook de rest van het spel hetzelfde, inclusief de volgende rondes. Release-builds tonen niets van de code en schudden altijd willekeurig.

## Bestanden

| Bestand | Inhoud |
| --- | --- |
| `web/index.html` | De webversie van het spel: één HTML-bestand, open het in een browser |
| `Config/Shared.xcconfig` | Gedeelde build-instellingen; laadt `Local.xcconfig` als die bestaat |
| `Config/Local.xcconfig.example` | Voorbeeld voor je eigen `Local.xcconfig` met je Team ID |
| `Jokeren/Cards.swift` | Kaarten, het deck en de controle van sets en rijen (`analyze`) |
| `Jokeren/AI.swift` | Hoe de computer combinaties in zijn hand zoekt, en de moeilijkheidsgraden |
| `Jokeren/RoundCode.swift` | De code van een ronde: seed, aantal spelers en beginner |
| `Jokeren/Game.swift` | Spelverloop, jouw acties, beurten van de computer en de puntentelling |
| `Jokeren/Strings.swift` | Alle teksten in het Nederlands en het Engels, en de taalkeuze |
| `Jokeren/Settings.bundle/` | De taalkeuze in de Instellingen-app |
| `Jokeren/Views/ContentView.swift` | Het speellaken: tegenstanders, stapels, tafel en je hand |
| `Jokeren/Views/CardViews.swift` | Kaarten, combinaties, knoppen en de layout die over meerdere regels loopt |
| `Jokeren/Views/CardBacks.swift` | De acht achterkanten van de kaarten en de keuze daarvan bij *Nieuw spel* |
| `Jokeren/Views/Sheets.swift` | Nieuw spel, rondeuitslag, spelregels en verloop |
| `JokerenTests/` | Unit tests (Swift Testing) voor de spelregels, de computer en het spelverloop |

## Tests

Druk in Xcode op **Cmd+U**, of draai ze vanaf de terminal:

```sh
xcodebuild test -project Jokeren.xcodeproj -scheme Jokeren \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

De tests dekken:

- **Kaarten** (`CardsTests`): het deck van 108 kaarten, strafpunten en kaartnamen.
- **Combinaties** (`AnalyzeTests`): sets, rijen, aas laag en hoog, niet rond, jokers en hun waarde.
- **Computer** (`AITests`, `AITurnTests`): combinaties zoeken, uitkomen, aflegkaart pakken, aanleggen, jokers ruilen en uitgaan.
- **Spelverloop** (`GameTests`): pakken, de aflegkaart-regel, uitkomen met de drempel, aanleggen, joker ruilen, uitgaan, punten en einde van het spel.
- **Taal** (`LocalizationTests`): taalkeuze via de instelling en de toesteltaal de Engelse en Nederlandse teksten en de keuze van de achterkant.
- **Moeilijkheidsgraden** (`DifficultyTests`): Makkelijk tegen Normaal, Normaal tegen Moeilijk en Makkelijk tegen Moeilijk spelen elk 30 potjes, en Normaal tegen Moeilijk 300 omdat het verschil daar klein is (hele spellen tot 100 strafpunten, om en om beginnend). De test faalt als de makkelijkere graad vaker wint dan de moeilijkere. Elk potje heeft een vaste seed, dus de uitslag is herhaalbaar.
- **Code van een ronde** (`RoundCodeTests`): codes lezen en schrijven, dezelfde kaarten bij dezelfde code (ook na opnieuw schudden, in latere rondes en na bewaren) en laden van spellen zonder code.
- **Simulatie** (`SimulationTests`): twintig volledige rondes tussen vier computerspelers; daarna moeten alle 108 kaarten nog precies één keer bestaan en moet elke combinatie op tafel geldig zijn.

`TestHelpers.swift` heeft een korte notatie voor kaarten: `cards("5H 6H * AS")` (B = boer, V = vrouw, H = heer, `*` = joker).

## Spelregels in de app

- Twee spellen van 52 kaarten plus 4 jokers; iedere speler krijgt 13 kaarten.
- Pak een kaart van de stapel of de aflegstapel. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken.
- Een set is 3–4 gelijke waarden in verschillende kleuren. Een rij is minstens 3 opeenvolgende kaarten van één kleur. De aas telt laag of hoog, niet rond.
- Om uit te komen heb je de eerste keer minstens 30 punten nodig (instelbaar: 30, 40 of 51).
- Na het uitkomen mag je aanleggen en jokers ruilen.
- Strafpunten voor kaarten in je hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde.
