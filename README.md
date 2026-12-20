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

## Online spelen (prototype)

Je kunt met meerdere mensen tegelijk aan één tafel spelen. Een kleine server in `server/` deelt de kaarten, controleert elke zet en stuurt elke speler alleen zijn eigen hand; van de anderen ziet de app alleen het aantal kaarten. Zo kunnen later ook een web- en een Android-app met dezelfde server meespelen.

### De server starten

Je hebt **Node.js 22.18 of nieuwer** nodig (Node draait de TypeScript zelf). Er zijn geen npm-pakketten nodig.

```sh
cd server
npm start          # luistert op ws://localhost:8080
npm test           # tests voor de regels, de tafel en de server
```

Instellingen via de omgeving: `PORT` (standaard 8080), `GRACE_SECONDS` (hoe lang een weggevallen speler heeft om terug te komen, standaard 10) en `AI_DELAY_MS` (denkpauze van de computer, standaard 900).

### Spelen

1. In de app: **Nieuw spel → Online spelen**. Vul je naam in.
2. **Tafel maken**: je krijgt een code van 4 letters. Geef die aan de andere spelers; zij kiezen **Meedoen** en typen de code.
3. Wie de tafel maakte, kiest eventueel **Computers erbij** (lege stoelen) en tikt op **Start**. De spelregels van zijn toestel gelden.
4. Het serveradres staat onderaan het scherm Online spelen. In de simulator is dat `ws://localhost:8080`; op een iPhone het adres van je Mac, bijvoorbeeld `ws://192.168.1.10:8080`.

Zonder tweede telefoon kun je meespelen met de bot-client:

```sh
cd server
npm run bot -- --join ABCD --name Anna                         # doet mee aan tafel ABCD
npm run bot -- --join ABCD --name Anna --drop-after 2 --back-after 25
                         # verbreekt na 2 beurten de verbinding en komt na 25 s terug
```

### Wegvallen en terugkomen

- Valt een speler weg, dan zien de anderen bij zijn naam **verbinding weg…** en een melding.
- Is hij na de wachttijd niet terug, dan **speelt de computer zijn plaats**. Bij zijn naam staat dan in oranje **Computer speelt voor Anna**, er verschijnt een melding en het staat in het verloop.
- Komt hij terug (de app verbindt vanzelf opnieuw, of na het opnieuw openen via **Online spelen → Terug naar tafel**), dan krijgt hij zijn plaats terug. Was de computer al met zijn beurt bezig, dan maakt die de beurt eerst af.
- Een eigen verbroken verbinding zie je bovenaan (*Verbinding verbroken. Opnieuw verbinden…*); de app probeert het steeds opnieuw met het token dat hij bij binnenkomst kreeg.

| Lobby | Computer speelt voor een weggevallen speler | Verloop |
| --- | --- | --- |
| ![Lobby](docs/screenshots/online-lobby.png) | ![Computer speelt voor Anna](docs/screenshots/computer-speelt-voor.png) | ![Verloop](docs/screenshots/online-verloop.png) |

### Hoe het in elkaar zit

- `server/src/cards.ts`, `ai.ts` en `game.ts`: dezelfde regels als `Cards.swift`, `AI.swift` en `Game.swift`. Verander je een regel, doe het dan op beide plekken.
- `server/src/room.ts`: één tafel (stoelen, tokens, overname door de computer, wat elke speler ziet), zonder netwerkcode, zodat hij later in een Cloudflare Durable Object kan draaien.
- `server/src/server.ts` en `websocket.ts`: de WebSocket-server. Berichten zijn JSON: `create`, `join`, `resume`, `start`, `draw`, `open`, `meld`, `layoff`, `swap`, `undoTake`, `undoSwaps`, `discard`, `ready`, `leave`. De server antwoordt met `joined`, `state` en `error` (met een foutcode die de app vertaalt).
- `Jokeren/OnlineGame.swift`: verbindt met `URLSessionWebSocketTask`, zet de toestand van de server in een gewone `Game` (jij bent altijd speler 0) en stuurt je zetten via het protocol `GameRemote`. Daardoor gebruikt het online spel dezelfde speltafel als het spel tegen de computer. Klaarleggen voor het uitkomen gebeurt in de app; bij **Uitkomen** gaan alle combinaties tegelijk naar de server.
- Nog niet gedaan: inloggen, tegenstanders zoeken, de server online zetten (nu alleen lokaal) en online spellen in een overzicht bewaren.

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

## Bestanden

| Bestand | Inhoud |
| --- | --- |
| `server/` | De server voor online spelen (TypeScript, Node.js), met tests en een bot-client |
| `Jokeren/OnlineGame.swift` | Online spelen: verbinding met de server en de toestand voor de speltafel |
| `Jokeren/Views/OnlineViews.swift` | Online spelen, de lobby, en de meldingen en labels aan tafel |
| `web/index.html` | De webversie van het spel: één HTML-bestand, open het in een browser |
| `Config/Shared.xcconfig` | Gedeelde build-instellingen; laadt `Local.xcconfig` als die bestaat |
| `Config/Local.xcconfig.example` | Voorbeeld voor je eigen `Local.xcconfig` met je Team ID |
| `Jokeren/Cards.swift` | Kaarten, het deck en de controle van sets en rijen (`analyze`) |
| `Jokeren/AI.swift` | Hoe de computer combinaties in zijn hand zoekt, en de moeilijkheidsgraden |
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

De 120 tests dekken:

- **Kaarten** (`CardsTests`): het deck van 108 kaarten, strafpunten en kaartnamen.
- **Combinaties** (`AnalyzeTests`): sets, rijen, aas laag en hoog, niet rond, jokers en hun waarde.
- **Computer** (`AITests`, `AITurnTests`): combinaties zoeken, uitkomen, aflegkaart pakken, aanleggen, jokers ruilen en uitgaan.
- **Spelverloop** (`GameTests`): pakken, de aflegkaart-regel, uitkomen met de drempel, aanleggen, joker ruilen, uitgaan, punten en einde van het spel.
- **Taal** (`LocalizationTests`): taalkeuze via de instelling en de toesteltaal de Engelse en Nederlandse teksten en de keuze van de achterkant.
- **Online** (`OnlineGameTests`): zetten gaan naar de server, de toestand van de server op de speltafel, meldingen als iemand wegvalt of terugkomt, en de uitslag.
- **Moeilijkheidsgraden** (`DifficultyTests`): Makkelijk tegen Normaal, Normaal tegen Moeilijk en Makkelijk tegen Moeilijk spelen elk 30 potjes (hele spellen tot 100 strafpunten, om en om beginnend). De test faalt als de makkelijkere graad vaker wint dan de moeilijkere. Elk potje heeft een vaste seed, dus de uitslag is herhaalbaar.
- **Simulatie** (`SimulationTests`): twintig volledige rondes tussen vier computerspelers; daarna moeten alle 108 kaarten nog precies één keer bestaan en moet elke combinatie op tafel geldig zijn.

`TestHelpers.swift` heeft een korte notatie voor kaarten: `cards("5H 6H * AS")` (B = boer, V = vrouw, H = heer, `*` = joker).

## Spelregels in de app

- Twee spellen van 52 kaarten plus 4 jokers; iedere speler krijgt 13 kaarten.
- Pak een kaart van de stapel of de aflegstapel. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken.
- Een set is 3–4 gelijke waarden in verschillende kleuren. Een rij is minstens 3 opeenvolgende kaarten van één kleur. De aas telt laag of hoog, niet rond.
- Om uit te komen heb je de eerste keer minstens 30 punten nodig (instelbaar: 30, 40 of 51).
- Na het uitkomen mag je aanleggen en jokers ruilen.
- Strafpunten voor kaarten in je hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde.
