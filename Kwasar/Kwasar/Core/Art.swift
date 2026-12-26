/// A colour with components from 0 to 255.
struct RGB: Hashable {
    let r, g, b: UInt8
    init(_ hex: UInt32) {
        r = UInt8(hex >> 16 & 255); g = UInt8(hex >> 8 & 255); b = UInt8(hex & 255)
    }
}

/// A small palette, in the spirit of the sixteen colours of an 8-bit home computer.
enum Palette {
    static let black = RGB(0x05060F), white = RGB(0xF4F4F4), gray = RGB(0x8C93A8), dark = RGB(0x3A3F5C)
    static let blue = RGB(0x3B4CCA), sky = RGB(0x7C8CFF), cyan = RGB(0x5FE0F0), green = RGB(0x2FA84F)
    static let lime = RGB(0x86E07A), red = RGB(0xC8372D), coral = RGB(0xFF7A6B), yellow = RGB(0xF2D85C)
    static let orange = RGB(0xF29B38), purple = RGB(0xA34FC0), pink = RGB(0xE79BF0)
    static let rock = RGB(0x4A2F5E), rockLight = RGB(0x8A5AA0), rockDark = RGB(0x2A1B3D)

    static let letters: [Character: RGB] = [
        "K": black, "W": white, "s": gray, "d": dark, "b": blue, "B": sky, "c": cyan, "g": green, "G": lime,
        "r": red, "R": coral, "Y": yellow, "o": orange, "p": purple, "P": pink,
        "x": rock, "X": rockLight, "z": rockDark,
    ]
}

/// The pictures of the game, drawn as text: one letter is one pixel, a dot is transparent.
enum Sprite: String, CaseIterable {
    case ship, shipUp, flameA, flameB, drone, shot, shotUp, missile, capsule
    case jellyA, jellyB, hunter, carrier, turret, enemyBullet
    case plate, coreClosed, coreHurt
    case blastA, blastB, blastC, rockA, rockB, rockC, life

    var rows: [String] {
        switch self {
        case .ship: [
            "WWs.....................",
            ".sBBs...................",
            "..bBBBs.................",
            "..dbBBBBWWWWs...........",
            "ddsssBBBBBWWcccs........",
            "dWWWWWWWWWWWcccccWWs....",
            "ddsssssBBBBBBWWWWWWWWWWW",
            "..dbbbbbbbbbbbsssss.....",
            "..rRRRRrrdddd...........",
            ".rRRr...................",
            "rrr.....................",
        ]
        case .shipUp: [
            "WWWs....................",
            ".sBBBs..................",
            "..bBBBBs................",
            "..dbBBBBBWWWWs..........",
            "ddsBBBBBBBWWWcccs.......",
            "dWWWWWWWWWWWWccccWWWs...",
            "ddssssssBBBBBBWWWWWWWWWW",
            "..dbbbbbbbbbbsssss......",
            "..rrRRrrdd..............",
        ]
        case .flameA: ["..oY", "roYW", "..oY"]
        case .flameB: ["....oY", "rrooYW", "....oY"]
        case .drone: [
            "..cccc..",
            ".cBBBBc.",
            "cBWWBBbc",
            "cBWBBBbc",
            "cBBBBbbc",
            "cBBBbbbc",
            ".cbbbbc.",
            "..cccc..",
        ]
        case .shot: ["cWWWWWWW", "cWWWWWWW"]
        case .shotUp: ["....WW", "...WWW", "..WWW.", ".WWW..", "cWW...", "cc...."]
        case .missile: ["rr.....", ".sWWWWR", ".sWWWWR", "rr....."]
        case .capsule: [
            "..YYYYYYYY..",
            ".YooooooooY.",
            "YooWWooooooY",
            "YooWWooooorY",
            "YoooooooorrY",
            "YooooooorrrY",
            ".YrrrrrrrrY.",
            "..YYYYYYYY..",
        ]
        case .jellyA: [
            "....GGGG....",
            "..GGWWGGGG..",
            ".GGWGGGGGGg.",
            "GGGGGGGGGGGg",
            "GKKGGGGKKGGg",
            "GKRKGGKRKGgg",
            "gGGGGGGGGGgg",
            ".gggggggggg.",
            ".g..gg..gg..",
            "g...g....g..",
            "g...gg....g.",
        ]
        case .jellyB: [
            "....GGGG....",
            "..GGWWGGGG..",
            ".GGWGGGGGGg.",
            "GGGGGGGGGGGg",
            "GKKGGGGKKGGg",
            "GKRKGGKRKGgg",
            "gGGGGGGGGGgg",
            ".gggggggggg.",
            "..gg..gg..g.",
            "..g....g...g",
            ".g....gg...g",
        ]
        case .hunter: [
            "...........PPPp.",
            "........PPPPpp..",
            ".....sPPPPpp....",
            "..ssWWPPPPPpppp.",
            "WWWKKWPPPPPPPppp",
            "ssWKKWPPPPPpppoo",
            "..ssWWpppppppp..",
            ".....sppppdd....",
            "........ppppdd..",
            "...........pppd.",
        ]
        case .carrier: Sprite.hunter.rows.map { row in
            String(row.map { $0 == "P" ? "Y" : $0 == "p" ? "o" : $0 })
        }
        case .turret: [
            "WW............",
            "sWWs..........",
            ".dsWWs........",
            "...dsWRRRRr...",
            "....RRRWWRRr..",
            "...RRRRWRRRRr.",
            "...rRRRRRRRrr.",
            "..ssssssssssss",
            ".sdddddddddddd",
            ".dddddddddddd.",
        ]
        case .enemyBullet: [".RR.", "RWWR", "RWWR", ".RR."]
        case .plate: [
            "...ssssss...",
            ".ssWWWWsss..",
            "ssWWsssssss.",
            "sWWssddsssdd",
            "sWssdYYdssdd",
            "sssdYWoYdsdd",
            "sssdYooYdsdd",
            "sssssYYdssdd",
            "sssssddssddd",
            ".ssssssssdd.",
            "..dsssssdd..",
            "...dddddd...",
        ]
        case .coreClosed, .coreHurt: Sprite.core(hurt: self == .coreHurt)
        case .blastA: [
            "............",
            "............",
            "............",
            "....YYYY....",
            "...YWWWWY...",
            "...YWWWWY...",
            "...YWWWWY...",
            "...YWWWWY...",
            "....YYYY....",
            "............",
            "............",
            "............",
        ]
        case .blastB: [
            "....oo......",
            ".o.oYYoo..o.",
            "..oYYYYYoo..",
            ".oYYWWWYYYo.",
            "oYYWWWWWWYo.",
            ".oYWWWWWWYYo",
            "oYYWWWWWWYYo",
            ".oYWWWWWWYo.",
            ".oYYYWWYYYo.",
            "..ooYYYYoo..",
            ".o..oYYo..o.",
            ".....oo.....",
        ]
        case .blastC: [
            "..r....o...r",
            ".r..o......r",
            "...o....o...",
            "r.....Y...o.",
            "..o......Y..",
            "o....o.....r",
            "...Y........",
            ".o......o..o",
            "....o.......",
            "r.....Y..o..",
            "..r........r",
            ".....r..r...",
        ]
        case .rockA: ["X..XXX..", "XXXXxXXX", "xXxxxxXx", "xxxzxxxx", "xzxxxzxx", "xxxxxxxz", "zxxzxxxx", "xxxxxxzx"]
        case .rockB: [".XXX..XX", "XXxXXXXx", "XxxxXxxx", "xxzxxxxx", "xxxxxzxx", "zxxxxxxx", "xxxzxxzx", "xxxxxxxx"]
        case .rockC: ["....XX..", "XXXXXXXX", "xxXxxxxX", "xxxxzxxx", "xzxxxxxx", "xxxxxxzx", "xxzxxxxx", "zxxxxzxx"]
        case .life: ["Ws.....", ".BBWc..", "WWWWWWW", ".rRr..."]
        }
    }

    var width: Int { rows[0].count }
    var height: Int { rows.count }

    /// The eye of the boss: a shaded ball with a slit pupil.
    private static func core(hurt: Bool) -> [String] {
        let size = 30
        return (0..<size).map { row in
            String((0..<size).map { column -> Character in
                let x = Double(column) - 14.5, y = Double(row) - 14.5
                let distance = (x * x + y * y).squareRoot()
                if distance > 14.8 { return "." }
                if distance > 12.6 { return x + y < 0 ? "s" : "d" }
                if hurt { return distance > 10 ? "Y" : "W" }
                let px = x + 3
                if px * px / 5 + y * y / 40 < 1 { return "K" }
                let iris = (px * px + y * y).squareRoot()
                if iris < 5 { return "Y" }
                if iris < 8 { return "o" }
                if x < -2, y < -5, x > -7, y > -10 { return "W" }
                return x + y > 7 ? "r" : "R"
            })
        }
    }
}

/// A font of 5 by 7 pixels. Each glyph is five columns; the lowest bit is the top pixel.
enum Font {
    static let width = 5, height = 7, advance = 6

    static let glyphs: [Character: [UInt8]] = [
        "A": [0x7E, 0x11, 0x11, 0x11, 0x7E], "B": [0x7F, 0x49, 0x49, 0x49, 0x36], "C": [0x3E, 0x41, 0x41, 0x41, 0x22],
        "D": [0x7F, 0x41, 0x41, 0x22, 0x1C], "E": [0x7F, 0x49, 0x49, 0x49, 0x41], "F": [0x7F, 0x09, 0x09, 0x09, 0x01],
        "G": [0x3E, 0x41, 0x49, 0x49, 0x7A], "H": [0x7F, 0x08, 0x08, 0x08, 0x7F], "I": [0x00, 0x41, 0x7F, 0x41, 0x00],
        "J": [0x20, 0x40, 0x41, 0x3F, 0x01], "K": [0x7F, 0x08, 0x14, 0x22, 0x41], "L": [0x7F, 0x40, 0x40, 0x40, 0x40],
        "M": [0x7F, 0x02, 0x0C, 0x02, 0x7F], "N": [0x7F, 0x04, 0x08, 0x10, 0x7F], "O": [0x3E, 0x41, 0x41, 0x41, 0x3E],
        "P": [0x7F, 0x09, 0x09, 0x09, 0x06], "Q": [0x3E, 0x41, 0x51, 0x21, 0x5E], "R": [0x7F, 0x09, 0x19, 0x29, 0x46],
        "S": [0x46, 0x49, 0x49, 0x49, 0x31], "T": [0x01, 0x01, 0x7F, 0x01, 0x01], "U": [0x3F, 0x40, 0x40, 0x40, 0x3F],
        "V": [0x1F, 0x20, 0x40, 0x20, 0x1F], "W": [0x3F, 0x40, 0x38, 0x40, 0x3F], "X": [0x63, 0x14, 0x08, 0x14, 0x63],
        "Y": [0x07, 0x08, 0x70, 0x08, 0x07], "Z": [0x61, 0x51, 0x49, 0x45, 0x43],
        "0": [0x3E, 0x51, 0x49, 0x45, 0x3E], "1": [0x00, 0x42, 0x7F, 0x40, 0x00], "2": [0x42, 0x61, 0x51, 0x49, 0x46],
        "3": [0x21, 0x41, 0x45, 0x4B, 0x31], "4": [0x18, 0x14, 0x12, 0x7F, 0x10], "5": [0x27, 0x45, 0x45, 0x45, 0x39],
        "6": [0x3C, 0x4A, 0x49, 0x49, 0x30], "7": [0x01, 0x71, 0x09, 0x05, 0x03], "8": [0x36, 0x49, 0x49, 0x49, 0x36],
        "9": [0x06, 0x49, 0x49, 0x29, 0x1E],
        "-": [0x08, 0x08, 0x08, 0x08, 0x08], ".": [0x00, 0x60, 0x60, 0x00, 0x00], ":": [0x00, 0x36, 0x36, 0x00, 0x00],
        "!": [0x00, 0x00, 0x5F, 0x00, 0x00], ",": [0x00, 0x50, 0x30, 0x00, 0x00], "/": [0x20, 0x10, 0x08, 0x04, 0x02],
    ]

    static func width(of text: String, scale: Double = 1) -> Double {
        Double(text.count * advance - 1) * scale
    }
}
