import GameController
import SpriteKit
import UIKit

/// Draws the picture of the session with SpriteKit, and passes touches, controller and keyboard on to it.
final class GameScene: SKScene {
    let session: Session
    let sound = Sound()

    private let world = SKNode()
    private var nodes: [SKSpriteNode] = []
    private var sprites: [Sprite: SKTexture] = [:]
    private var glyphs: [Character: SKTexture] = [:]
    private var lastTime: TimeInterval?
    private var insets = (left: CGFloat(0), right: CGFloat(0))
    private var mainWasDown = false, pauseWasDown = false

    private static let highScoreKey = "highScore"

    override init() {
        session = Session(highScore: UserDefaults.standard.integer(forKey: Self.highScoreKey))
        super.init(size: CGSize(width: 844, height: 390))
        scaleMode = .resizeFill
        backgroundColor = UIColor(Palette.black)
        session.saveHighScore = { UserDefaults.standard.set($0, forKey: Self.highScoreKey) }
        addChild(world)
        for sprite in Sprite.allCases { sprites[sprite] = Self.texture(sprite.rows) }
        for (letter, columns) in Font.glyphs {
            glyphs[letter] = Self.texture((0..<Font.height).map { row in
                String(columns.map { $0 >> row & 1 == 1 ? "W" : "." })
            })
        }
        updateLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    override func didMove(to view: SKView) {
        view.isMultipleTouchEnabled = true
        sound.start()
    }

    override func didChangeSize(_ oldSize: CGSize) { updateLayout() }

    func setInsets(left: CGFloat, right: CGFloat) {
        insets = (left, right)
        updateLayout()
    }

    private func updateLayout() {
        guard size.height > 0, size.width > 0 else { return }
        let scale = size.height / Field.height
        world.setScale(scale)
        session.layout(width: size.width / scale, left: insets.left / scale, right: insets.right / scale)
    }

    // MARK: Drawing

    override func update(_ currentTime: TimeInterval) {
        let elapsed = lastTime.map { currentTime - $0 } ?? 0
        lastTime = currentTime
        readController()
        sound.play(session.advance(max(0, elapsed)))
        sound.setMusic(session.screen == .playing)
        show(session.picture())
    }

    /// The nodes are used again for every frame, so no memory is needed while playing.
    private func show(_ picture: [Drawable]) {
        while nodes.count < picture.count {
            let node = SKSpriteNode()
            node.zPosition = CGFloat(nodes.count)
            nodes.append(node)
            world.addChild(node)
        }
        for (index, node) in nodes.enumerated() {
            guard index < picture.count else { node.isHidden = true; continue }
            let item = picture[index]
            node.isHidden = false
            switch item.content {
            case .sprite(let sprite):
                node.texture = sprites[sprite]
                node.colorBlendFactor = 0
            case .glyph(let letter):
                node.texture = glyphs[letter]
                node.color = UIColor(item.color)
                node.colorBlendFactor = 1
            case .box:
                node.texture = nil
                node.color = UIColor(item.color)
            }
            node.yScale = 1
            node.size = CGSize(width: item.size.x, height: item.size.y)
            node.yScale = item.flipped ? -1 : 1
            node.position = CGPoint(x: item.position.x, y: item.position.y)
            node.alpha = item.alpha
        }
    }

    private static func texture(_ rows: [String]) -> SKTexture {
        let size = CGSize(width: rows[0].count, height: rows.count)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            for (y, row) in rows.enumerated() {
                for (x, letter) in row.enumerated() {
                    guard let color = Palette.letters[letter] else { continue }
                    UIColor(color).setFill()
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .nearest
        return texture
    }

    // MARK: Input

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: world)
            session.touchBegan(touch.hash, at: Vec(point.x, point.y))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let now = touch.location(in: world), before = touch.previousLocation(in: world)
            session.touchMoved(touch.hash, by: Vec(now.x - before.x, now.y - before.y))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { session.touchEnded(touch.hash) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }

    /// Controller: stick or d-pad, A and menu. Keyboard, handy in the simulator: arrows, space and P.
    private func readController() {
        var direction = Vec(), main = false, pause = false
        if let pad = GCController.current?.extendedGamepad {
            let stick = Vec(Double(pad.leftThumbstick.xAxis.value), Double(pad.leftThumbstick.yAxis.value))
            let cross = Vec(Double(pad.dpad.xAxis.value), Double(pad.dpad.yAxis.value))
            direction = cross.length > stick.length ? cross : stick
            main = pad.buttonA.isPressed
            pause = pad.buttonMenu.isPressed
        }
        if let keys = GCKeyboard.coalesced?.keyboardInput {
            func down(_ code: GCKeyCode) -> Bool { keys.button(forKeyCode: code)?.isPressed ?? false }
            direction.x += (down(.rightArrow) ? 1 : 0) - (down(.leftArrow) ? 1 : 0)
            direction.y += (down(.upArrow) ? 1 : 0) - (down(.downArrow) ? 1 : 0)
            main = main || down(.spacebar)
            pause = pause || down(.keyP)
        }
        session.setStick(direction)
        if main, !mainWasDown { session.pressMain() }
        if pause, !pauseWasDown { session.pressPause() }
        mainWasDown = main
        pauseWasDown = pause
    }
}

private extension UIColor {
    convenience init(_ color: RGB) {
        self.init(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
    }
}
