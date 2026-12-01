import SpriteKit
import SwiftUI
import UIKit

@Observable
final class FlappyArcadeState {
    var score: Int = 0
    var highScore: Int = UserDefaults.standard.integer(forKey: "com.zit.github.flappyHighScore")
    var isGameOver: Bool = false
    var isMuted: Bool = false

    func recordScore(_ newScore: Int) {
        score = newScore
        if newScore > highScore {
            highScore = newScore
            UserDefaults.standard.set(newScore, forKey: "com.zit.github.flappyHighScore")
        }
    }
}

/// SpriteKit scene built strictly to `/spritekit` review checklist:
/// - `didMove(to:)` handles setup (`physicsWorld.contactDelegate = self`, `zPosition` layers)
/// - `SKPhysicsContactDelegate` queues collisions instead of mutating physics mid-step
/// - Delta-time frame-independent scrolling + `.removeFromParent()` cleanup on offscreen rocks
final class FlappyOctocatScene: SKScene, SKPhysicsContactDelegate {
    private struct PhysicsCategory {
        nonisolated static let player: UInt32 = 0b0001
        nonisolated static let obstacle: UInt32 = 0b0010
        nonisolated static let scoreGate: UInt32 = 0b0100
        nonisolated static let ground: UInt32 = 0b1000
    }

    weak var arcadeState: FlappyArcadeState?

    private var playerNode: SKSpriteNode!
    private var groundStripA: SKSpriteNode!
    private var groundStripB: SKSpriteNode!
    private var lastUpdateTime: TimeInterval = 0
    private var spawnAccumulator: TimeInterval = 0
    private var isPlaying: Bool = false
    private var isDead: Bool = false
    private var pendingHit: Bool = false
    private var pendingScoreGateNodes: [SKNode] = []

    private var flapTextures: [SKTexture] = []
    private var deathTextures: [SKTexture] = []

    override func didMove(to view: SKView) {
        view.ignoresSiblingOrder = true
        backgroundColor = UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1.0)

        physicsWorld.gravity = CGVector(dx: 0, dy: -9.2)
        physicsWorld.contactDelegate = self

        loadTextures()
        resetWorld()
    }

    private func loadTextures() {
        flapTextures = (1...7).map { idx in
            let tex = SKTexture(imageNamed: "flappy-Player_\(idx)")
            tex.filteringMode = .nearest
            return tex
        }
        deathTextures = (8...12).map { idx in
            let tex = SKTexture(imageNamed: "flappy-Player_wDeath\(idx)")
            tex.filteringMode = .nearest
            return tex
        }
    }

    func resetWorld() {
        removeAllChildren()
        isPlaying = false
        isDead = false
        pendingHit = false
        pendingScoreGateNodes.removeAll()
        spawnAccumulator = 0
        arcadeState?.score = 0
        arcadeState?.isGameOver = false

        setupParallaxClouds()
        setupGround()
        setupPlayer()
    }

    private func setupParallaxClouds() {
        let cloudTex = SKTexture(imageNamed: "flappy-cloud")
        cloudTex.filteringMode = .nearest
        for i in 0..<3 {
            let cloud = SKSpriteNode(texture: cloudTex)
            cloud.setScale(1.8)
            cloud.alpha = 0.45
            cloud.zPosition = -5
            cloud.position = CGPoint(
                x: CGFloat(i + 1) * (size.width * 0.42),
                y: size.height * CGFloat(0.62 + Double(i % 2) * 0.12)
            )
            addChild(cloud)
            let drift = SKAction.sequence([
                SKAction.moveBy(x: -(size.width + 220), y: 0, duration: TimeInterval(14 + i * 3)),
                SKAction.moveTo(x: size.width + 110, duration: 0),
            ])
            cloud.run(SKAction.repeatForever(drift))
        }
    }

    private func setupGround() {
        let groundTex = SKTexture(imageNamed: "flappy-ground")
        groundTex.filteringMode = .nearest
        let groundHeight: CGFloat = 86

        groundStripA = SKSpriteNode(texture: groundTex, size: CGSize(width: size.width + 8, height: groundHeight))
        groundStripA.anchorPoint = .zero
        groundStripA.position = .zero
        groundStripA.zPosition = 5
        addChild(groundStripA)

        groundStripB = SKSpriteNode(texture: groundTex, size: CGSize(width: size.width + 8, height: groundHeight))
        groundStripB.anchorPoint = .zero
        groundStripB.position = CGPoint(x: size.width, y: 0)
        groundStripB.zPosition = 5
        addChild(groundStripB)

        let floorBodyNode = SKNode()
        floorBodyNode.position = CGPoint(x: size.width * 0.5, y: groundHeight * 0.5)
        let body = SKPhysicsBody(rectangleOf: CGSize(width: size.width * 2, height: groundHeight))
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.ground
        floorBodyNode.physicsBody = body
        addChild(floorBodyNode)
    }

    private func setupPlayer() {
        let initialTex = flapTextures.first ?? SKTexture()
        playerNode = SKSpriteNode(texture: initialTex, size: CGSize(width: 54, height: 54))
        playerNode.position = CGPoint(x: size.width * 0.30, y: size.height * 0.54)
        playerNode.zPosition = 10

        let body = SKPhysicsBody(circleOfRadius: 20)
        body.isDynamic = false
        body.allowsRotation = true
        body.categoryBitMask = PhysicsCategory.player
        body.collisionBitMask = PhysicsCategory.ground | PhysicsCategory.obstacle
        body.contactTestBitMask = PhysicsCategory.ground | PhysicsCategory.obstacle | PhysicsCategory.scoreGate
        playerNode.physicsBody = body
        addChild(playerNode)

        if !flapTextures.isEmpty {
            let flapAnim = SKAction.animate(with: flapTextures, timePerFrame: 0.08)
            playerNode.run(SKAction.repeatForever(flapAnim), withKey: "flap")
        }
    }

    private func spawnRockPair() {
        let gapHeight: CGFloat = 168
        let minCenterY: CGFloat = 190
        let maxCenterY: CGFloat = max(minCenterY + 60, size.height - 190)
        let centerY = CGFloat.random(in: minCenterY...maxCenterY)
        let spawnX = size.width + 70
        let rockWidth: CGFloat = 68
        let rockHeight: CGFloat = size.height * 0.65

        let upperTex = SKTexture(imageNamed: "flappy-UpperRock")
        upperTex.filteringMode = .nearest
        let lowerTex = SKTexture(imageNamed: "flappy-LowerRock")
        lowerTex.filteringMode = .nearest

        let container = SKNode()
        container.position = CGPoint(x: spawnX, y: 0)
        container.zPosition = 3

        let upper = SKSpriteNode(texture: upperTex, size: CGSize(width: rockWidth, height: rockHeight))
        upper.position = CGPoint(x: 0, y: centerY + gapHeight * 0.5 + rockHeight * 0.5)
        upper.physicsBody = SKPhysicsBody(rectangleOf: CGSize(width: rockWidth - 10, height: rockHeight - 8))
        upper.physicsBody?.isDynamic = false
        upper.physicsBody?.categoryBitMask = PhysicsCategory.obstacle
        container.addChild(upper)

        let lower = SKSpriteNode(texture: lowerTex, size: CGSize(width: rockWidth, height: rockHeight))
        lower.position = CGPoint(x: 0, y: centerY - gapHeight * 0.5 - rockHeight * 0.5)
        lower.physicsBody = SKPhysicsBody(rectangleOf: CGSize(width: rockWidth - 10, height: rockHeight - 8))
        lower.physicsBody?.isDynamic = false
        lower.physicsBody?.categoryBitMask = PhysicsCategory.obstacle
        container.addChild(lower)

        let gate = SKNode()
        gate.name = "scoreGate"
        gate.position = CGPoint(x: rockWidth * 0.5, y: centerY)
        let gateBody = SKPhysicsBody(rectangleOf: CGSize(width: 8, height: gapHeight))
        gateBody.isDynamic = false
        gateBody.categoryBitMask = PhysicsCategory.scoreGate
        gate.physicsBody = gateBody
        container.addChild(gate)

        addChild(container)

        let distance = size.width + 180
        let move = SKAction.sequence([
            SKAction.moveBy(x: -distance, y: 0, duration: TimeInterval(distance / 175.0)),
            SKAction.removeFromParent(),
        ])
        container.run(move, withKey: "scroll")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isDead {
            resetWorld()
            return
        }
        if !isPlaying {
            isPlaying = true
            playerNode.physicsBody?.isDynamic = true
        }
        playerNode.physicsBody?.velocity = CGVector(dx: 0, dy: 0)
        playerNode.physicsBody?.applyImpulse(CGVector(dx: 0, dy: 34))
        HapticFeedback.tap()
    }

    func didBegin(_ contact: SKPhysicsContact) {
        let mask = contact.bodyA.categoryBitMask | contact.bodyB.categoryBitMask
        if (mask & PhysicsCategory.scoreGate) != 0 {
            if let gateNode = (contact.bodyA.categoryBitMask == PhysicsCategory.scoreGate ? contact.bodyA.node : contact.bodyB.node) {
                pendingScoreGateNodes.append(gateNode)
            }
        } else if (mask & (PhysicsCategory.obstacle | PhysicsCategory.ground)) != 0 {
            pendingHit = true
        }
    }

    override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdateTime == 0 ? 0 : min(currentTime - lastUpdateTime, 0.05)
        lastUpdateTime = currentTime

        // Process queued score gates safely outside physics step
        if !pendingScoreGateNodes.isEmpty {
            for gate in pendingScoreGateNodes where gate.parent != nil {
                gate.removeFromParent()
                let next = (arcadeState?.score ?? 0) + 1
                arcadeState?.recordScore(next)
                HapticFeedback.selection()
            }
            pendingScoreGateNodes.removeAll()
        }

        if pendingHit && !isDead {
            pendingHit = false
            triggerGameOver()
            return
        }

        guard isPlaying && !isDead else { return }

        // Scroll ground using delta time
        let scrollStep = CGFloat(175.0 * dt)
        groundStripA.position.x -= scrollStep
        groundStripB.position.x -= scrollStep
        if groundStripA.position.x <= -size.width {
            groundStripA.position.x = groundStripB.position.x + size.width
        }
        if groundStripB.position.x <= -size.width {
            groundStripB.position.x = groundStripA.position.x + size.width
        }

        // Tilt Octocat by vertical velocity
        if let dy = playerNode.physicsBody?.velocity.dy {
            let clamped = max(-0.85, min(0.55, dy * 0.0016))
            playerNode.zRotation = clamped
        }

        spawnAccumulator += dt
        if spawnAccumulator >= 1.65 {
            spawnAccumulator = 0
            spawnRockPair()
        }
    }

    private func triggerGameOver() {
        isDead = true
        arcadeState?.isGameOver = true
        HapticFeedback.error()

        for child in children {
            child.removeAction(forKey: "scroll")
        }
        playerNode.removeAction(forKey: "flap")
        if !deathTextures.isEmpty {
            playerNode.run(SKAction.animate(with: deathTextures, timePerFrame: 0.09))
        }
    }
}

struct FlappyOctocatArcadeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var arcadeState = FlappyArcadeState()
    @State private var scene: FlappyOctocatScene = {
        let s = FlappyOctocatScene(size: CGSize(width: 393, height: 852))
        s.scaleMode = .resizeFill
        return s
    }()

    var body: some View {
        ZStack {
            SpriteView(scene: scene, options: [.ignoresSiblingOrder])
                .ignoresSafeArea()
                .onAppear {
                    scene.arcadeState = arcadeState
                }

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image("flappy-pixel-close")
                            .renderingMode(.template)
                            .resizable()
                            .interpolation(.none)
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .padding(10)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .accessibilityLabel("Close Arcade")

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("SCORE \(arcadeState.score)")
                            .font(ZitTypography.pixel(22))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text("BEST \(arcadeState.highScore)")
                            .font(ZitTypography.pixel(13))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                Spacer()

                if arcadeState.isGameOver {
                    VStack(spacing: 12) {
                        Text("GAME OVER")
                            .font(ZitTypography.pixel(28))
                            .foregroundStyle(.white)
                        Text("Tap anywhere to launch again")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(PrimerPalette.fgMuted)
                    }
                    .padding(24)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .transition(.scale.combined(with: .opacity))
                }

                Spacer()
            }
        }
    }
}
