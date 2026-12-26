# Kwasar (prototype)

Een horizontale shoot-'em-up voor iPhone, in de geest van de MSX-spellen uit de jaren tachtig. Kwasar is een werktitel. De code, tekeningen, muziek en het level zijn eigen werk; er zit niets in van een bestaand spel. Dit project staat los van Potje Jokeren.

## Starten

Open `Kwasar/Kwasar.xcodeproj` in Xcode 16 of nieuwer en kies een iPhone met iOS 17 of nieuwer. Voor een echt toestel gebruikt het project het Team ID uit `Config/Local.xcconfig` in de hoofdmap, net als Jokeren.

## Besturing

| | Vliegen | Power-up gebruiken | Pauze |
|---|---|---|---|
| Aanraken | sleep met één vinger, waar je wilt | POWER | II |
| Controller | stick of d-pad | A | menuknop |
| Toetsenbord (simulator) | pijltjes | spatie | P |

Schieten gaat vanzelf.

## Spel

Elke capsule schuift het lampje op de balk een vakje op: SNEL, RAKET, DUBBEL, LASER, DRONE, SCHILD. Met POWER gebruik je het vakje dat brandt. Een capsule krijg je van een gele jager, of door een hele rij kwallen neer te schieten.

- **Normaal**: verlies je een schip, dan ga je op dezelfde plek verder. Je raakt één SNEL, één drone en je schild kwijt.
- **MSX-modus**: je raakt alles kwijt en gaat terug naar het laatste controlepunt. Vijanden schieten vaker en sneller.

Het level duurt ongeveer anderhalve minuut, met aan het eind een eindbaas.

## Code

- `Kwasar/Core`: de regels, het level, de tekeningen, het geluid en het beeld, in gewone Swift zonder iOS. Tekeningen zijn tekst in `Art.swift`: één letter is één pixel. Het level staat als lijst in `Level.swift`.
- `Kwasar/App`: de iOS-laag met SpriteKit, aanraking, controller en audio.
- `KwasarTests`: tests. Die draaien in Xcode, en zonder Xcode met `swift test` in deze map.

## Nog niet

App-icoon, Engelse teksten, iPad-indeling, meer levels en Game Center.
