# Jokeren voor iOS

Het kaartspel Jokeren als SwiftUI-app voor iPhone en iPad. Je speelt tegen 1 tot 3 computertegenstanders.

## Openen en draaien

1. Open `Jokeren.xcodeproj` in **Xcode 16 of nieuwer**.
2. Kies een simulator (bijvoorbeeld iPhone 16) en druk op ▶︎ (Cmd+R).
3. Wil je het spel op je eigen toestel spelen? Kies dan bij *Signing & Capabilities* je eigen team en pas zo nodig de bundle identifier `com.mrfeet.jokeren` aan.

De app heeft iOS 17 of nieuwer nodig.

## Bestanden

| Bestand | Inhoud |
| --- | --- |
| `Jokeren/Cards.swift` | Kaarten, het deck en de controle van sets en rijen (`analyze`) |
| `Jokeren/AI.swift` | Hoe de computer combinaties in zijn hand zoekt |
| `Jokeren/Game.swift` | Spelverloop, jouw acties, beurten van de computer en de puntentelling |
| `Jokeren/Views/ContentView.swift` | Het speellaken: tegenstanders, stapels, tafel en je hand |
| `Jokeren/Views/CardViews.swift` | Kaarten, combinaties, knoppen en de layout die over meerdere regels loopt |
| `Jokeren/Views/Sheets.swift` | Nieuw spel, rondeuitslag, spelregels en verloop |

## Spelregels in de app

- Twee spellen van 52 kaarten plus 4 jokers; iedere speler krijgt 13 kaarten.
- Pak een kaart van de stapel of de aflegstapel. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken.
- Een set is 3–4 gelijke waarden in verschillende kleuren. Een rij is minstens 3 opeenvolgende kaarten van één kleur. De aas telt laag of hoog, niet rond.
- Om uit te komen heb je de eerste keer minstens 30 punten nodig (instelbaar: 30, 40 of 51).
- Na het uitkomen mag je aanleggen en jokers ruilen.
- Strafpunten voor kaarten in je hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde.
