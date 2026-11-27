import UIKit

final class GameView: UIView {
    private enum State {
        case menu
        case playing
        case gameOver
    }

    private struct Obstacle {
        var x: CGFloat
        var y: CGFloat
        var isLantern: Bool
    }

    private let gold = UIColor(rgb: 0xFCD34D)
    private let mint = UIColor(rgb: 0x99F6E4)
    private let pale = UIColor(rgb: 0xD9FBF5)
    private let ink = UIColor(rgb: 0x081A2B)
    private let scoreKey = "riverDash.bestScore"

    private var state: State = .menu
    private var obstacles: [Obstacle] = []
    private var displayLink: CADisplayLink?
    private var previousTimestamp: CFTimeInterval?
    private var elapsed: CGFloat = 0
    private var spawnTimer: CGFloat = 0
    private var score = 0
    private var bestScore = 0
    private var boatX: CGFloat = 0
    private var isScenePaused = false

    private var menuArea: CGRect { bounds.inset(by: safeAreaInsets) }
    private var riverLeft: CGFloat { bounds.width * 0.11 }
    private var riverRight: CGFloat { bounds.width * 0.89 }
    private var boatY: CGFloat { bounds.height * 0.78 }

    private lazy var actionButton: UIButton = {
        let button = UIButton(type: .system)
        button.backgroundColor = gold
        button.setTitleColor(ink, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 19, weight: .bold)
        button.accessibilityIdentifier = "river-dash-action"
        button.addTarget(self, action: #selector(startGame), for: .touchUpInside)
        return button
    }()

    private let badgeView: UIImageView = {
        let imageView = UIImageView(image: UIImage(named: "apple.png"))
        imageView.contentMode = .scaleAspectFit
        return imageView
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        backgroundColor = ink
        isMultipleTouchEnabled = false
        bestScore = UserDefaults.standard.integer(forKey: scoreKey)
        addSubview(actionButton)
        addSubview(badgeView)
        updateControls()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopDisplayLink()
        } else {
            startDisplayLinkIfNeeded()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = menuArea
        let isMenu = state == .menu
        let buttonHeight: CGFloat = isMenu ? 64 : 62
        let buttonWidth = area.width * (isMenu ? 0.76 : 0.64)
        let preferredButtonY = area.minY + area.height * (isMenu ? 0.47 : 0.53)
        let badgeWidth = min(area.width * 0.58, 250)
        let badgeHeight = badgeWidth * 0.35
        let lowestBadgeY = area.maxY - badgeHeight - 16
        let spaceBelowMenuButton: CGFloat = 72
        let buttonY = isMenu
            ? min(preferredButtonY, lowestBadgeY - spaceBelowMenuButton - buttonHeight)
            : preferredButtonY
        actionButton.frame = CGRect(
            x: area.midX - buttonWidth / 2,
            y: buttonY,
            width: buttonWidth,
            height: buttonHeight
        )
        actionButton.layer.cornerRadius = buttonHeight / 2

        let preferredBadgeY = area.minY + area.height * 0.74
        let badgeY = max(preferredBadgeY, actionButton.frame.maxY + spaceBelowMenuButton)
        badgeView.frame = CGRect(
            x: area.midX - badgeWidth / 2,
            y: min(badgeY, lowestBadgeY),
            width: badgeWidth,
            height: badgeHeight
        )
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        drawSky(context)
        switch state {
        case .menu:
            drawMenu()
        case .playing, .gameOver:
            drawRiver(context)
            drawHUD(context)
            drawObstacles(context)
            drawBoat(context)
            if state == .gameOver {
                drawGameOver(context)
            }
        }
    }

    private func drawSky(_ context: CGContext) {
        drawGradient(context, in: bounds, from: UIColor(rgb: 0x07182A), to: UIColor(rgb: 0x104A5E))
        for index in 0..<20 {
            let x = (CGFloat(index) * 97 + 32).truncatingRemainder(dividingBy: max(bounds.width, 1))
            let y = 28 + (CGFloat(index) * 47).truncatingRemainder(dividingBy: max(bounds.height * 0.35, 1))
            let radius: CGFloat = index.isMultiple(of: 3) ? 2.2 : 1.2
            fillCircle(context, x: x, y: y, radius: radius, color: .white.withAlphaComponent(0.49))
        }
    }

    private func drawMenu() {
        let area = menuArea
        drawText("RIVER DASH", x: area.midX, y: area.minY + area.height * 0.28, size: min(42, area.width * 0.12), weight: .bold)

        let instructionsY = actionButton.frame.maxY + 27
        drawText("Drag to steer  •  Lantern +10", x: area.midX, y: instructionsY, size: 14, color: pale)
        drawText("Rock ends the run", x: area.midX, y: instructionsY + 21, size: 14, color: pale)
    }

    private func drawRiver(_ context: CGContext) {
        let river = CGRect(x: riverLeft, y: 0, width: riverRight - riverLeft, height: bounds.height)
        drawGradient(context, in: river, from: UIColor(rgb: 0x0E6880), to: UIColor(rgb: 0x053048))

        context.saveGState()
        context.clip(to: river)
        context.setStrokeColor(mint.withAlphaComponent(0.31).cgColor)
        context.setLineWidth(2)
        for row in 0..<Int(bounds.height / 90 + 2) {
            let y = 116 + CGFloat(row - 1) * 90 + (elapsed * 90).truncatingRemainder(dividingBy: 90)
            let x = riverLeft + 22 + CGFloat(row % 2) * 18
            context.move(to: CGPoint(x: x, y: y))
            context.addQuadCurve(to: CGPoint(x: x + 86, y: y), control: CGPoint(x: x + 44, y: y - 8))
            context.addQuadCurve(to: CGPoint(x: x + 174, y: y), control: CGPoint(x: x + 132, y: y + 8))
            context.strokePath()
        }
        context.restoreGState()

        let bank = UIColor(rgb: 0x205B4E)
        let leaf = UIColor(rgb: 0x337959)
        fill(context, CGRect(x: 0, y: 0, width: riverLeft, height: bounds.height), color: bank)
        fill(context, CGRect(x: riverRight, y: 0, width: bounds.width - riverRight, height: bounds.height), color: bank)
        for index in 0..<14 {
            let x = index.isMultiple(of: 2) ? riverLeft - 12 : riverRight + 12
            let y = 85 + (CGFloat(index) * 101 + elapsed * 26).truncatingRemainder(dividingBy: max(bounds.height, 1))
            fillCircle(context, x: x, y: y, radius: 14, color: leaf)
            fill(context, CGRect(x: x - 2, y: y, width: 4, height: 26), color: bank)
        }
    }

    private func drawHUD(_ context: CGContext) {
        let inset = safeAreaInsets.top
        let color = pale.withAlphaComponent(0.75)
        fill(context, CGRect(x: 0, y: 0, width: bounds.width, height: inset + 76), color: ink.withAlphaComponent(0.65))
        drawText("SCORE", x: 22, y: inset + 22, size: 13, weight: .bold, color: color, alignment: .left)
        drawText("\(score)", x: 22, y: inset + 50, size: 26, weight: .bold, alignment: .left)
        drawText("BEST  \(bestScore)", x: bounds.width - 22, y: inset + 29, size: 13, weight: .bold, color: color, alignment: .right)
        drawText("FLOW  \(1 + Int(elapsed / 12))", x: bounds.width - 22, y: inset + 51, size: 13, weight: .bold, color: color, alignment: .right)
    }

    private func drawObstacles(_ context: CGContext) {
        for obstacle in obstacles {
            let center = CGPoint(x: obstacle.x, y: obstacle.y)
            if obstacle.isLantern {
                let colors = [gold.withAlphaComponent(0.63).cgColor, gold.withAlphaComponent(0).cgColor]
                if let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil) {
                    context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 34, options: [])
                }
                fillCircle(context, x: center.x, y: center.y, radius: 12, color: gold)
                fillCircle(context, x: center.x - 3, y: center.y - 3, radius: 4, color: UIColor(rgb: 0xFFF7BF))
                let cap = UIColor(rgb: 0x805120)
                fill(context, CGRect(x: center.x - 9, y: center.y - 15, width: 18, height: 5), color: cap)
                fill(context, CGRect(x: center.x - 2, y: center.y - 21, width: 4, height: 6), color: cap)
            } else {
                fillCircle(context, x: center.x, y: center.y, radius: 22, color: UIColor(rgb: 0x42444D))
                fillCircle(context, x: center.x - 7, y: center.y - 6, radius: 9, color: UIColor(rgb: 0x5B6068))
                fillCircle(context, x: center.x + 9, y: center.y + 7, radius: 8, color: UIColor(rgb: 0x26353E))
            }
        }
    }

    private func drawBoat(_ context: CGContext) {
        let x = boatX
        let y = boatY + sin(elapsed * 5) * 2.2
        context.setFillColor(ink.withAlphaComponent(0.35).cgColor)
        context.fillEllipse(in: CGRect(x: x - 34, y: y + 16, width: 68, height: 13))

        let hull = UIBezierPath()
        hull.move(to: CGPoint(x: x - 34, y: y - 8))
        hull.addLine(to: CGPoint(x: x + 34, y: y - 8))
        hull.addLine(to: CGPoint(x: x + 21, y: y + 19))
        hull.addQuadCurve(to: CGPoint(x: x - 21, y: y + 19), controlPoint: CGPoint(x: x, y: y + 30))
        hull.close()
        UIColor(rgb: 0xF68B54).setFill()
        hull.fill()

        UIColor(rgb: 0xFFB966).setFill()
        UIBezierPath(roundedRect: CGRect(x: x - 19, y: y - 19, width: 38, height: 22), cornerRadius: 8).fill()
        fillCircle(context, x: x, y: y - 24, radius: 9, color: UIColor(rgb: 0x243B45))
        fill(context, CGRect(x: x - 13, y: y - 32, width: 26, height: 5), color: UIColor(rgb: 0xFACD6A))
    }

    private func drawGameOver(_ context: CGContext) {
        fill(context, bounds, color: UIColor(rgb: 0x03121F).withAlphaComponent(0.80))
        let area = menuArea
        drawText("CURRENT ENDS", x: area.midX, y: area.minY + area.height * 0.34, size: 34, weight: .bold)
        drawText("You gathered \(score) points", x: area.midX, y: area.minY + area.height * 0.40, size: 16, color: pale)
        drawText("Best run  \(bestScore)", x: area.midX, y: area.minY + area.height * 0.44, size: 16, color: pale)
    }

    private func drawGradient(_ context: CGContext, in rect: CGRect, from: UIColor, to: UIColor) {
        let colors = [from.cgColor, to.cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) else { return }
        context.saveGState()
        context.clip(to: rect)
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
        context.restoreGState()
    }

    private func fill(_ context: CGContext, _ rect: CGRect, color: UIColor) {
        context.setFillColor(color.cgColor)
        context.fill(rect)
    }

    private func fillCircle(_ context: CGContext, x: CGFloat, y: CGFloat, radius: CGFloat, color: UIColor) {
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func drawText(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        size: CGFloat,
        weight: UIFont.Weight = .regular,
        color: UIColor = .white,
        alignment: NSTextAlignment = .center
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color
        ]
        let string = text as NSString
        let measured = string.size(withAttributes: attributes)
        var left = x
        if alignment == .center {
            left -= measured.width / 2
        } else if alignment == .right {
            left -= measured.width
        }
        string.draw(at: CGPoint(x: left, y: y - measured.height / 2), withAttributes: attributes)
    }

    private func updateControls() {
        actionButton.isHidden = state == .playing
        actionButton.setTitle(state == .menu ? "START RUN" : "RUN AGAIN", for: .normal)
        badgeView.isHidden = state != .menu
        setNeedsLayout()
    }

    @objc private func startGame() {
        state = .playing
        score = 0
        elapsed = 0
        spawnTimer = 0.2
        obstacles.removeAll(keepingCapacity: true)
        boatX = bounds.midX
        updateControls()
        startDisplayLinkIfNeeded()
        setNeedsDisplay()
    }

    private func endGame() {
        state = .gameOver
        if score > bestScore {
            bestScore = score
            UserDefaults.standard.set(bestScore, forKey: scoreKey)
        }
        stopDisplayLink()
        updateControls()
        setNeedsDisplay()
    }

    private func startDisplayLinkIfNeeded() {
        guard state == .playing, window != nil, !isScenePaused, displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        previousTimestamp = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let lastTimestamp = previousTimestamp ?? link.timestamp
        previousTimestamp = link.timestamp
        update(delta: CGFloat(min(link.timestamp - lastTimestamp, 0.05)))
        setNeedsDisplay()
    }

    private func update(delta: CGFloat) {
        elapsed += delta
        spawnTimer -= delta
        if spawnTimer <= 0 {
            spawnTimer = max(0.42, 0.95 - elapsed * 0.008)
            let start = riverLeft + 26
            let x = CGFloat.random(in: start...max(start, riverRight - 26))
            obstacles.append(Obstacle(x: x, y: -28, isLantern: Double.random(in: 0..<1) > 0.43))
        }

        let speed = 240 + min(elapsed * 11, 250)
        var index = 0
        while index < obstacles.count {
            obstacles[index].y += speed * delta
            let obstacle = obstacles[index]
            let hitDistance: CGFloat = (obstacle.isLantern ? 24 : 28) + 31 * 0.45
            if abs(obstacle.x - boatX) < hitDistance && abs(obstacle.y - boatY) < hitDistance {
                guard obstacle.isLantern else {
                    endGame()
                    return
                }
                score += 10
                obstacles.remove(at: index)
            } else if obstacle.y > bounds.height + 42 {
                obstacles.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    func pauseForScene() {
        isScenePaused = true
        stopDisplayLink()
    }

    func resumeFromScene() {
        isScenePaused = false
        startDisplayLinkIfNeeded()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        steer(with: touches)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        steer(with: touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        steer(with: touches)
    }

    private func steer(with touches: Set<UITouch>) {
        guard state == .playing, let x = touches.first?.location(in: self).x else { return }
        boatX = max(riverLeft + 33, min(x, riverRight - 33))
        setNeedsDisplay()
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
