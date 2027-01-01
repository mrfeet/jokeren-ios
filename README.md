# Potje Jokeren voor iOS

Het kaartspel Jokeren als SwiftUI-app voor iPhone en iPad. Je speelt tegen 1 tot 3 computertegenstanders, of online met 2 tot 4 mensen via Game Center.

## Talen

De app is in het Nederlands en het Engels. Je kiest de taal in de Instellingen-app: **Instellingen → Potje Jokeren → Taal**, of via de knop *Taal wijzigen in Instellingen* bij *Nieuw spel*.

- **Automatisch** (standaard): Nederlands als de eerste voorkeurstaal van het toestel Nederlands is (`nl`, `nl-NL`, `nl-BE`), anders Engels.
- **Nederlands** of **English**: altijd die taal.

Kom je terug in de app, dan wisselt hij direct van taal, ook midden in een spel. In het Nederlands heten de plaatjes B, V en H, in het Engels J, Q en K. Alle teksten staan in `Jokeren/Strings.swift`; de instelling staat in `Jokeren/Settings.bundle`.

## Lessen

Bij de eerste start (als er nog geen spellen zijn) vraagt de app of je wilt leren hoe het werkt. Daar staat ook een schakelaar *Lees de teksten voor*; dat is dezelfde instelling als *Spraakassistentie*. Later vind je de lessen bij *Nieuw spel → Lessen*.

- **Leer jokeren**: drie lessen die samen één vaste ronde tegen Anna zijn. Elke les begint precies waar de vorige stopt.
- **Leer de app kennen**: één beurt met alle handelingen, voor wie Jokeren al kent.

Een ballonnetje wijst aan wat je moet doen. Een andere tik verandert niets en geeft een korte aanwijzing. De kaarten, de stapel en wat Anna aflegt liggen vast; verder speelt Anna als de makkelijke computer. Lessen gebruiken altijd de standaardregels, worden niet bewaard en tellen niet mee voor achievements.

## Moeilijkheidsgraad

Bij *Nieuw spel* kies je onder *Moeilijkheid* hoe sterk de computertegenstanders spelen. De keuze wordt onthouden.

- **Makkelijk**: pakt nooit van de aflegstapel, legt een willekeurige kaart af, ruilt geen jokers en legt per beurt hooguit één kaart aan.
- **Normaal** (standaard): de gewone computer.
- **Moeilijk**: zoekt bij het uitkomen de beste verdeling van zijn hele hand in combinaties, en gooit eerst zijn dure kaarten weg zodra een tegenstander nog vijf kaarten of minder heeft.

## Achterkant van de kaarten

Bij *Nieuw spel* kies je onder *Achterkant van de kaarten* uit acht ontwerpen: Bordeaux (standaard), Ruitjes, Jokerster, Zuurstok, Stippen, Art deco, Golven en Sterrennacht. De keuze wordt onthouden en geldt meteen voor de stapel en de kaarten van de tegenstanders.

## Kaartanimaties

Kaarten gaan zichtbaar van en naar de stapels, de handen en de tafel, ook bij het uitdelen. De snelheid kies je bij *Instellingen* (het tandwiel) of in de Instellingen-app, onder *Kaartanimaties*. De keuze geldt voor alle spellen.

- **Geen**: alles ligt meteen op zijn plek.
- **Langzaam** (standaard): ongeveer 0,9 seconde per kaart; uitdelen duurt hooguit ongeveer 4 seconden.
- **Snel**: ongeveer 0,3 seconde per kaart.

Computerspelers wachten tot de vorige kaart ligt. Kaarten die een tegenstander van de gedekte stapel pakt, blijven gesloten. Staat *Verminder beweging* van iOS aan, dan bewegen de kaarten niet.

## Spraakassistentie

Zet je bij *Instellingen* (het tandwiel) of in de Instellingen-app *Spraakassistentie* aan, dan leest de telefoon voor wie er aan de beurt is ("Jij bent aan de beurt", "Speler één is aan de beurt") en welke tekst er boven je kaarten staat. Dat gaat in de taal van de app en geldt voor alle spellen. Standaard staat het uit.

- Tegenstanders tellen van links naar rechts; namen worden bij de beurt niet genoemd.
- De stem klinkt ook als de telefoon op stil staat en volgt het gewone volume. Muziek van andere apps gaat even zachter.
- De stem kies je in de app, bij *Instellingen → Stem*, apart voor Nederlands en Engels. Tik op een stem om hem te horen. De stem die in iOS zelf gekozen is, geldt niet: sinds iOS 26 krijgen apps die keuze niet meer betrouwbaar door.
- Meer of betere stemmen download je bij *Instellingen → Toegankelijkheid → Lezen en spreken → Stemmen* (vóór iOS 26 heet dat menu *Gesproken materiaal*). *Stemmen* verschijnt daar pas als *Spreek selectie uit* of *Spreek scherm uit* aanstaat. Siri-stemmen zijn niet beschikbaar voor apps.
- Computerspelers wachten tot de zin over hun beurt is uitgesproken.
- Staat VoiceOver aan, dan leest VoiceOver de teksten voor.

Een nieuwe tekst boven de kaarten (`Game.message`) wordt vanzelf voorgelezen.

## Vuurwerk

Win je het hele spel, dan is er ongeveer 12 seconden vuurwerk over het hele scherm, achter de tekst van de eindstand, ook bij een gedeelde winst en online. Bij het winnen van een ronde, of als een tegenstander het spel wint, is er geen vuurwerk. Staat *Verminder beweging* van iOS aan, dan zie je een stilstaand beeld.

Bij het vuurwerk klinkt een overwinningsliedje (`Jokeren/victory.m4a`). De maat valt samen met de knallen: elke 0,6 seconde een tel. Het liedje volgt de stilknop van de telefoon, stopt als je verdergaat en blijft weg als een andere app al muziek speelt.

Op de iPhone voel je bij elke knal een tik, en in de finale zijn de tikken het sterkst (`Jokeren/VictoryHaptics.swift`). Dat gebeurt ook als het liedje wegblijft. De instellingen van iOS voor trillingen (*Horen en voelen*) bepalen of je ze voelt, ook op stil. De iPad, de Mac en de simulator trillen niet.

## Probleem melden

Onderaan *Instellingen* (het tandwiel) en bij een afgelopen spel staat **Probleem melden**. De knop opent een mail aan dev@potje-jokeren.nl met een tekstbestand als bijlage. Is Mail niet ingesteld, dan opent het deelmenu van iOS. De speler ziet het bestand en verstuurt zelf.

In het bestand staan:

- de versies van de app en iOS;
- alle instellingen van de app en de opties voor een nieuw spel;
- bij een melding vanuit een spel ook de opties van dat spel, de codes van de rondes, de stand (jouw hand, de tafel, de stapels), het hele verloop van begin tot eind en jouw exacte zetten om het spel na te spelen.

Van andere spelers staat er alleen hoeveel kaarten ze hebben. In een online spel heten ze *Speler 2*, *Speler 3* enzovoort; hun namen gaan niet mee. Kom je na een herstart van de app terug in een online spel, dan begint het verloop bij het laatste stuk dat de gastheer stuurt. Een nieuwe instelling of speloptie hoort ook in `ProblemReport`.

## Achievements

Veertien achievements in Game Center. Ze tellen tegen de computer en online; *Aan tafel* alleen online. Bij het naspelen van een melding telt niets mee.

| Achievement | Wanneer | Punten |
| --- | --- | --- |
| Uitgekomen! | Voor het eerst uitgekomen | 10 |
| Eerste winst | Een heel spel gewonnen (ook gedeeld, en ook een spel van één ronde) | 25 |
| Aan tafel | Een online spel uitgespeeld | 25 |
| Jokerdief | Een joker van tafel geruild | 25 |
| Lange rij | In één keer een rij van 7 of meer kaarten gelegd; aanleggen telt niet | 50 |
| Zonder hulp | Uitgekomen zonder joker | 25 |
| Hoge inzet | Een spel gewonnen met uitkomen vanaf 51 punten | 50 |
| In één klap | Uitgekomen en uitgegaan in dezelfde beurt | 100 |
| Schone lei | Een spel van minstens twee rondes gewonnen met 0 strafpunten | 100 |
| Drie op een rij | In één spel drie rondes achter elkaar gewonnen | 75 |
| Stamgast | 100 rondes gespeeld (met voortgang) | 75 |
| Kampioen | 50 spellen gewonnen (met voortgang) | 100 |
| Volle hand | Troostprijs: een ander gaat uit en jij bent nog niet uitgekomen | 10 |
| Valse start | Troostprijs: een spel tot 100 strafpunten verloren met 100 of meer strafpunten in de eerste ronde | 25 |

- `Jokeren/Achievements.swift` bepaalt wanneer iets verdiend is en bewaart de voortgang op het toestel. Wie niet is ingelogd bij Game Center, krijgt zijn achievements bij de volgende keer inloggen.
- Namen, beschrijvingen en punten staan in `GameCenter/achievements.json`, de plaatjes in `GameCenter/images/`. `GameCenter/make_images.py` tekent de plaatjes; `GameCenter/make_gamekit.py` maakt van alles samen `GameCenter/Achievements.gamekit`, dat Xcode 26 of nieuwer naar App Store Connect kan sturen.
- Een achievement-ID is `com.mrfeet.jokeren.` plus de naam uit `Achievement`. Die kan na het aanmaken in App Store Connect niet meer veranderen.

## Online spelen via Game Center

Met 2 tot 4 mensen tegelijk aan één tafel, rechtstreeks tussen de toestellen (GameKit, `GKMatch`). Er is geen eigen server. Tegen de computer spelen werkt zoals altijd, zonder in te loggen.

1. Kies in het overzicht of bij *Nieuw spel* voor **Online spelen**. Ben je niet ingelogd bij Game Center, dan staat daar hoe dat moet.
2. **Spelers uitnodigen of zoeken** opent het scherm van Game Center.
3. Is iedereen verbonden, dan is één toestel de **gastheer**: de speler met het laagste Game Center-kenmerk. Dat hoeft dus niet degene te zijn die uitnodigde. De gastheer kiest de regels, zet er eventueel computerspelers bij en tikt op **Start**.

### Verschillende versies van de app

Een online spel begint alleen als alle toestellen dezelfde versie van de berichten hebben (`Wire.version`). Anders zegt de app wie moet bijwerken:

- Is jouw app ouder dan die van een andere speler, dan staat er dat jouw versie te oud is, met een knop naar de App Store.
- Hebben andere spelers een oudere app, dan staan hun namen erbij.
- Komt allebei voor, dan zie je alleen dat je zelf moet bijwerken.

Versies van de app van vóór deze melding tonen nog de algemene tekst dat niet iedereen dezelfde versie heeft.

De knop gebruikt het numerieke Apple-ID van de app: `appID` in `Jokeren/AppStorePage.swift`. Het komt uit App Store Connect, bij *App-informatie*. De link werkt pas als de app in de App Store staat.

### Wegvallen en terugkomen

- Valt iemand weg, dan speelt na ongeveer 10 seconden de computer die plaats verder. Iedereen ziet **Computer speelt voor …**.
- De gastheer stuurt de wegvaller een nieuwe uitnodiging via Game Center. Daarnaast kan de wegvaller **Terug naar tafel** kiezen, op tafel of bij *Online spelen* (ook na een herstart van de app). De plaats hoort bij de Game Center-speler.
- Valt de gastheer weg, dan neemt een vaste reserve het na ongeveer 5 seconden over. De oude gastheer komt terug als gewone speler.
- Met drie of meer mensen neemt de reserve het alleen over als een meerderheid de gastheer kwijt is. Ook een gastheer die bijna niemand meer bereikt, stopt. Zo speelt iemand die alleen zelf offline is, niet in zijn eentje verder.

### Bekende beperkingen

- **Nog niet getest met echte toestellen en Game Center-accounts.** De tests gebruiken een netwerk in het geheugen.
- GameKit heeft geen functie om zelf in een oude match terug te stappen, en automatisch opnieuw uitnodigen (`shouldReinviteDisconnectedPlayer`) werkt alleen met twee spelers. Bij drie of vier spelers gebruikt de app `addPlayers(to:matchRequest:)`. Volgens de documentatie voegt dat spelers aan een lopende match toe, maar terugkeren na wegvallen beschrijft Apple niet.
- De gastheer en de reserve hebben alle kaarten in het geheugen van hun toestel. De app toont ze niet, maar tegen een aangepaste app beschermt dit niet; daarvoor is een eigen server nodig.
- Vallen de gastheer en de reserve tegelijk weg, dan kan het spel niet verder.
- Met twee mensen kunnen na een verbroken verbinding beide toestellen verder spelen tegen de computer. Komen ze weer bij elkaar, dan geldt het spel van de nieuwste gastheer.
- Een online spel wordt niet bewaard en telt niet mee bij de afgelopen spellen.

### Game Center op een echt toestel

In de simulator staat Game Center aan. Voor een toestel zet je deze regel in `Config/Local.xcconfig`:

```
JOKEREN_GAME_CENTER = YES
```

Daar is een betaald Apple Developer-account voor nodig, met Game Center aan voor de app in App Store Connect. Zonder die regel bouwt de app gewoon voor een toestel; *Online spelen* legt dan uit dat het in deze versie niet kan.

### Hoe het in elkaar zit

- **Transport** (`OnlineTransport`): verstuurt berichten en weet wie er verbonden is. `GameKitTransport` is de echte, `MemoryTransport` die voor de tests. Een WebSocket kan er later naast.
- **Gastheer** (`OnlineHost`): schudt, deelt en controleert elke zet met dezelfde regels uit `Game.swift` als offline. De afzender komt van GameKit, nooit uit het bericht. Elke speler krijgt alleen de eigen hand.
- **Tafel** (`OnlineTable`): kiest de gastheer, zet de ontvangen toestand in een gewone `Game` (jij bent altijd speler 0) en regelt de overname. Elke nieuwe gastheer krijgt een hoger termijnnummer (`epoch`); berichten uit een oude termijn tellen niet.
- **Berichten** (`Wire`): JSON met een versienummer, zo dicht mogelijk bij het server-prototype.

Schermen bekijken zonder Game Center kan met een demo-tafel (alleen in Debug-builds): start de app met `-onlineDemo lobby`, `table`, `away`, `computer`, `offline`, `outdated` of `othersOutdated`.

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

In een debug-build (gewoon starten vanuit Xcode) staat onder de titelbalk de code van de huidige ronde, bijvoorbeeld `K7F2QX-3-1`. Tik erop om hem te kopiëren. In het verloop, tijdens het spel en bij een afgelopen spel, staan de codes van alle gespeelde rondes. Vul je die code in bij *Nieuw spel*, dan begint het spel met dezelfde handen, dezelfde stapel en dezelfde beginner. De delen van de code:

- `K7F2QX`: de seed waarmee geschud is.
- `3`: het aantal spelers. Dit gaat voor het gekozen aantal tegenstanders.
- `1`: wie begint (1 = jij, 2 = Anna, 3 = Bram, 4 = Cor).

De spelregels, de moeilijkheid en de stand zitten niet in de code. Kies je die hetzelfde en speel je dezelfde zetten, dan verloopt ook de rest van het spel hetzelfde, inclusief de volgende rondes. Release-builds tonen niets van de code en schudden altijd willekeurig; de codes staan daar alleen in het bestand van *Probleem melden*.

### Een melding naspelen

In een debug-build staat bij *Nieuw spel* ook **Melding naspelen…**. Kies daar het tekstbestand van *Probleem melden* (bijvoorbeeld eerst uit de mail bewaard in Bestanden). Je loopt dan zet voor zet door het spel, vooruit, terug of per ronde, of je laat het afspelen.

- Onderaan het bestand staan de regels, de code van de eerste ronde en al jouw zetten als JSON (`ReplayScript`). De computer speelt zijn beurten zelf opnieuw.
- Bij elke zet staat een controlegetal van de hele tafel (`Game.checksum`). Loopt het spel anders dan toen, dan meldt het scherm vanaf welke zet. Dat gebeurt als de computer in deze versie van de app anders speelt; gebruik dan de versie die in de melding staat.
- Een spel dat begon in een versie zonder deze zetten, is na te spelen vanaf de eerstvolgende ronde. Verandert er iets aan het schudden, de regels of de computer, dan kunnen oudere meldingen anders lopen.
- Online spellen zijn niet na te spelen.

Een online spel heeft geen code, ook niet in een debug-build en ook niet bij de gastheer: wie de code kent, kent alle kaarten.

## Website op de NAS zetten

`./deploy-website.sh` zet de map `website/` met `rsync` via SSH op de Synology. Het script laat eerst zien wat er verandert en doet pas iets als je `ja` typt; met `--preview` blijft het bij kijken.

1. Zet op de NAS SSH aan (Configuratiescherm > Terminal & SNMP) en rsync (Bestandsservices > rsync).
2. Kopieer `Config/deploy-website.conf.example` naar `Config/deploy-website.conf` en vul adres, gebruikersnaam en map in. Dat bestand komt niet in git.
3. De map moet al bestaan op de NAS en een eigen map binnen de gedeelde map zijn. De eerste keer verwijdert het script niets; daarna ruimt het alleen in die map bestanden op die niet meer in `website/` staan.

Zonder SSH-sleutel vraagt het script één keer om je NAS-wachtwoord.

## Bestanden

| Bestand | Inhoud |
| --- | --- |
| `website/` | De website over de app: voorpagina, `ondersteuning/`, `privacy/` en screenshots, met de Engelse versies in `en/`; alleen HTML zonder JavaScript. Voer elke wijziging in beide talen door |
| `deploy-website.sh` | Zet `website/` op de Synology NAS |
| `Config/Shared.xcconfig` | Gedeelde build-instellingen; laadt `Local.xcconfig` als die bestaat |
| `Config/Local.xcconfig.example` | Voorbeeld voor je eigen `Local.xcconfig` met je Team ID |
| `Jokeren/Cards.swift` | Kaarten, het deck en de controle van sets en rijen (`analyze`) |
| `Jokeren/AI.swift` | Hoe de computer combinaties in zijn hand zoekt, en de moeilijkheidsgraden |
| `Jokeren/RoundCode.swift` | De code van een ronde: seed, aantal spelers en beginner |
| `Jokeren/Game.swift` | Spelverloop, jouw acties, beurten van de computer en de puntentelling |
| `Jokeren/Lesson.swift` | De lessen: de vaste kaarten, de stappen en welke tik aan de beurt is |
| `Jokeren/LessonTexts.swift` | De teksten van de lessen in het Nederlands en het Engels |
| `Jokeren/Views/LessonView.swift` | Het welkomstscherm, de lijst met lessen en het ballonnetje |
| `Jokeren/Achievements.swift` | De achievements: wanneer ze verdiend zijn, en het bewaren van de voortgang |
| `GameCenter/` | Teksten, punten en plaatjes van de achievements voor App Store Connect |
| `Jokeren/HandOrder.swift` | De volgorde van je hand: op kleur of op waarde, met zwart en rood om en om |
| `Jokeren/Hints.swift` | De speloptie *Hints*: wat er oplicht en wat er wiebelt als je even niets doet |
| `Jokeren/Moves.swift` | Zetten en regels van het verloop als gegevens |
| `Jokeren/Online/` | Online spelen: berichten, gastheer, tafel, Game Center en de demo-tafel |
| `Jokeren/Views/OnlineViews.swift` | Online spelen, de lobby en de meldingen op tafel |
| `Config/Jokeren.entitlements` | Het recht om Game Center te gebruiken (zie *Game Center op een echt toestel*) |
| `Jokeren/Strings.swift` | Alle teksten in het Nederlands en het Engels, en de taalkeuze |
| `Jokeren/Settings.bundle/` | De taalkeuze, de kaartanimaties en de spraakassistentie in de Instellingen-app |
| `Jokeren/PrivacyInfo.xcprivacy` | Het privacymanifest voor de App Store: geen tracking, geen verzamelde gegevens, en de reden (`CA92.1`) voor het gebruik van `UserDefaults`. Gebruikt de app later een andere API uit de lijst van Apple, vul het dan aan |
| `Jokeren/Views/ContentView.swift` | Het speellaken: tegenstanders, stapels, tafel en je hand |
| `Jokeren/CardAnimation.swift` | De instelling *Kaartanimaties* en alle tijden daarvan |
| `Jokeren/CardMoves.swift` | Welke kaarten bewogen: het verschil tussen twee toestanden van de tafel |
| `Jokeren/CardAnimator.swift` | De kaarten die onderweg zijn, en het wachten van de computer daarop |
| `Jokeren/TableSpeech.swift` | De instelling *Spraakassistentie* en wat er te vertellen valt |
| `Jokeren/Speaker.swift` | Het voorlezen: volgorde, afbreken, stem en geluid |
| `Jokeren/VoiceChoice.swift`, `Jokeren/Views/VoicePickerView.swift` | De stemmen op het toestel en het scherm *Stem* |
| `Jokeren/AudioSession.swift` | Het geluid van de app, gedeeld door de spraakassistentie, het overwinningsliedje en het geluid bij een hint |
| `Jokeren/SoundPlayer.swift` | Speelt een geluidsbestand af zonder de hoofdthread op te houden |
| `Jokeren/VictoryMusic.swift` | Het overwinningsliedje bij het vuurwerk |
| `Jokeren/VictoryHaptics.swift` | De trillingen op de iPhone bij het vuurwerk |
| `Jokeren/HintSound.swift` | Het geluid bij het wiebelen van een hint |
| `Sound/make_wiggle.py` | Maakt dat geluid (`Jokeren/wiggle.m4a`) |
| `Jokeren/Views/CardFlightViews.swift` | De laag met vliegende kaarten boven de tafel |
| `Jokeren/Views/CardViews.swift` | Kaarten, combinaties, knoppen en de layout die over meerdere regels loopt |
| `Jokeren/Views/CardBacks.swift` | De acht achterkanten van de kaarten en de keuze daarvan bij *Nieuw spel* |
| `Jokeren/Views/Sheets.swift` | Nieuw spel, rondeuitslag en verloop |
| `Jokeren/ProblemReport.swift`, `Jokeren/Views/ReportProblemView.swift` | *Probleem melden*: het bestand met alle gegevens, en de knop met het mailvenster en het deelmenu |
| `Jokeren/ReplayScript.swift` | De zetten in een melding, en het controlegetal van de tafel |
| `Jokeren/Replayer.swift`, `Jokeren/Views/ReplayView.swift` | Een melding naspelen (alleen in debug-builds) |
| `Jokeren/Views/RulesView.swift` | De spelregels met kaartvoorbeelden, vanaf de tafel en bij *Nieuw spel* |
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
- **Losse aflegkaart** (`FreeDiscardTests`): de regel *Losse aflegkaart vrij pakken*, ook voor de computer, in regelsets en na bewaren.
- **Aanleggen na het uitkomen** (`LayOffNextTurnTests`): in de beurt van uitkomen niet bij anderen aanleggen en geen jokers van anderen ruilen, met de optie aan en uit, ook voor de computer, in de hints en na bewaren.
- **Hints** (`HighlightTests`, `HintTests`): welke combinaties oplichten met de optie aan en uit, en wat er wiebelt.
- **Volgorde van de hand** (`HandOrderTests`): sorteren op kleur en op waarde, met zwart en rood zo veel mogelijk om en om.
- **Kaartanimaties** (`CardAnimationTests`): de instelling, de tijden, welke kaarten bewegen en het wachten van de computer.
- **Spraakassistentie** (`SpeechTests`): wat er wordt voorgelezen, in welke volgorde, wat een lopende zin afbreekt en het wachten van de computer.
- **Taal** (`LocalizationTests`): taalkeuze via de instelling en de toesteltaal de Engelse en Nederlandse teksten en de keuze van de achterkant.
- **Online** (`OnlineTests`): volledige spellen met 2 en 4 toestellen op een netwerk in het geheugen, wat er werkelijk verstuurd wordt (nooit andermans kaarten of iets waaruit die te berekenen zijn), geweigerde en vervalste zetten, wegvallen, overname, terugkeer en een nieuwe gastheer.
- **Moeilijkheidsgraden** (`DifficultyTests`): Makkelijk tegen Normaal, Normaal tegen Moeilijk en Makkelijk tegen Moeilijk spelen elk 30 potjes, en Normaal tegen Moeilijk 300 omdat het verschil daar klein is (hele spellen tot 100 strafpunten, om en om beginnend). De test faalt als de makkelijkere graad vaker wint dan de moeilijkere. Elk potje heeft een vaste seed, dus de uitslag is herhaalbaar.
- **Code van een ronde** (`RoundCodeTests`): codes lezen en schrijven, dezelfde kaarten bij dezelfde code (ook na opnieuw schudden, in latere rondes en na bewaren) en laden van spellen zonder code.
- **Probleem melden** (`ProblemReportTests`): wat er in de melding staat, en dat het hele verloop bewaard blijft, ook online.
- **Melding naspelen** (`ReplayTests`): hele spellen op elke moeilijkheid, via het tekstbestand nagespeeld, met elke soort zet; ook na bewaren, bij een ouder spel en als er iets afwijkt.
- **Lessen** (`LessonTests`): elke stap van elke les, dat de lessen op elkaar aansluiten, dat een andere tik niets verandert en wat er wordt voorgelezen.
- **Achievements** (`AchievementTests`): wanneer elke achievement wel en niet verdiend is, de voortgang, inloggen en wisselen van speler, en of de lijst voor App Store Connect compleet is. `OnlineTests` telt mee in hele online spellen.
- **Patstelling** (`StuckTests`): de ronde stopt als niemand nog kan uitgaan, en nooit eerder; ook online, in de beurt van de computer en na het laden van een spel.
- **Simulatie** (`SimulationTests`): twintig volledige rondes tussen vier computerspelers; daarna moeten alle 108 kaarten nog precies één keer bestaan en moet elke combinatie op tafel geldig zijn.

`TestHelpers.swift` heeft een korte notatie voor kaarten: `cards("5H 6H * AS")` (B = boer, V = vrouw, H = heer, `*` = joker).

## Spelregels in de app

- Twee spellen van 52 kaarten plus 4 jokers; iedere speler krijgt 13 kaarten.
- Pak een kaart van de stapel of de aflegstapel. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken.
- Je legt een gekozen kaart af met de knop *Afleggen* of door op de aflegstapel te tikken.
- Met de regel *Losse aflegkaart vrij pakken* (standaard uit) mag je de aflegkaart houden zonder hem te gebruiken, zolang er één kaart op de aflegstapel ligt. Dat vervalt voor iedereen zodra iemand van de stapel pakt, tot de volgende ronde.
- *Sorteer* legt je hand op kleur of op waarde, met zwart en rood om en om als dat kan. Bij het delen ligt je hand op kleur.
- Met de optie *Hints* (standaard aan) lichten alleen de combinaties op waar je gekozen kaart bij past. Doe je in je beurt 20 seconden niets, dan wiebelt wat je kunt doen: eerst de stapels, daarna een combinatie in je hand, een kaart die je kunt aanleggen of ruilen (met de combinatie op tafel), of een knop. Staat de optie uit, dan lichten alle combinaties op en wiebelt er niets. Bij elke keer wiebelen klinkt een belletje (`Jokeren/wiggle.m4a`) met vijf snelle tikjes. Het volgt de stilknop van de telefoon en stopt zodra je iets doet.
- Een set is 3–4 gelijke waarden in verschillende kleuren. Een rij is minstens 3 opeenvolgende kaarten van één kleur. De aas telt laag of hoog, niet rond.
- Om uit te komen heb je de eerste keer minstens 30 punten nodig (instelbaar: 30, 40 of 51).
- Na het uitkomen mag je aanleggen en jokers ruilen. In de beurt waarin je uitkomt, mag je nog niet aanleggen bij combinaties van anderen en ook hun jokers nog niet ruilen; aanleggen bij je eigen combinaties mag wel. Dat geldt ook voor de computer en online. In de code is dit één speloptie (`layOffNextTurn`, standaard aan); er is nog geen schakelaar voor in de app.
- Strafpunten voor kaarten in je hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde.
- Je wint een ronde alleen door je laatste kaart af te leggen op de aflegstapel. Bij uitkomen, een combinatie leggen en aanleggen houd je dus altijd minstens één kaart over. Dat geldt ook voor de computer en online.
- Een ronde winnen mag pas als iedereen in die ronde een keer aan de beurt is geweest. Tot die tijd houd je bij het leggen minstens twee kaarten over: één om af te leggen en één op je hand. Wie als laatste zijn eerste beurt krijgt, mag dan al winnen. Dit is een vaste regel, geen speloptie.
- Heeft iedereen nog maar één of twee kaarten en past er niets meer op tafel, dan kan niemand meer uitgaan: een nieuwe combinatie kost drie kaarten en je houdt er dan geen over om af te leggen. De ronde stopt dan zonder winnaar en iedereen krijgt strafpunten voor zijn hand.
