import SpriteKit
import SwiftUI

/// A wood sign with a wax seal, anchored at its upper left corner.
final class ApiaryNameplate: SKNode {
    private let board = SKShapeNode()
    private let rim = SKShapeNode()
    private let seal = SKShapeNode()
    private let bee = SKSpriteNode(imageNamed: "bee")
    private let title = SKLabelNode(fontNamed: "ArialRoundedMTBold")

    override init() {
        super.init()
        board.fillTexture = .wood
        board.fillColor = .white
        board.strokeColor = UIColor(GameColors.insetOutline)
        board.lineWidth = 1.5
        addChild(board)

        rim.strokeColor = UIColor(GameColors.highlight.opacity(0.35))
        rim.lineWidth = 1
        board.addChild(rim)

        seal.fillColor = UIColor(GameColors.primaryButtonTop)
        seal.strokeColor = UIColor(GameColors.insetOutline)
        seal.lineWidth = 1.5
        board.addChild(seal)
        seal.addChild(bee)

        title.fontColor = UIColor(GameColors.foregroundOnDark)
        title.horizontalAlignmentMode = .left
        title.verticalAlignmentMode = .center
        board.addChild(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(name: String, maxWidth: CGFloat, height: CGFloat) {
        guard height > 0, maxWidth > height else { return }
        let radius = height * 0.5
        let textStart = height + 5
        let endInset = radius * 0.8
        title.fontSize = height * 0.48
        fitTitle(name, width: max(1, maxWidth - textStart - endInset))
        title.position = CGPoint(x: textStart, y: -radius)
        let width = min(maxWidth, textStart + ceil(title.frame.width) + endInset)
        let rect = CGRect(x: radius * 0.3, y: -height + 2, width: width - radius * 0.3, height: height - 4)
        board.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        rim.path = CGPath(roundedRect: rect.insetBy(dx: 3, dy: 3), cornerWidth: radius - 4, cornerHeight: radius - 4, transform: nil)

        let hex = CGMutablePath()
        for corner in 0..<6 {
            let angle = CGFloat(corner) * .pi / 3 + .pi / 2
            let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if corner == 0 { hex.move(to: point) } else { hex.addLine(to: point) }
        }
        hex.closeSubpath()
        seal.path = hex
        seal.position = CGPoint(x: radius, y: -radius)
        if let art = bee.texture?.size(), art.width > 0, art.height > 0 {
            let scale = height * 0.62 / max(art.width, art.height)
            bee.size = CGSize(width: art.width * scale, height: art.height * scale)
        }
    }

    private func fitTitle(_ name: String, width: CGFloat) {
        title.text = name
        guard title.frame.width > width else { return }
        var lower = 0
        var upper = name.count
        while lower < upper {
            let count = (lower + upper + 1) / 2
            title.text = name.prefix(count) + "…"
            if title.frame.width <= width {
                lower = count
            } else {
                upper = count - 1
            }
        }
        title.text = name.prefix(lower) + "…"
    }
}
