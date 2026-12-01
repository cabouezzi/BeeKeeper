//
//  ApiaryOverlay.swift
//  BeeKeeper
//
//  Created by Chaniel Ezzi on 9/9/23.
//

import SceneKit
import SpriteKit
import Combine
import SwiftUI

class ApiaryOverlay: SKScene {
    let resources = ResourceDisplayHud()
    let nameNode = SKTextNode(text: GameManager.shared.account.name, texture: .wood)
    
    let achievementsButton = SKButton(texture: SKTexture.achievements)
    let tasksButton = SKButton(texture: SKTexture.tasks)
    let mapButton = SKButton(texture: SKTexture.map)
    let shopButton = SKButton(texture: SKTexture.build)
    
    let beesButton: SKButton = SKButton(texture: SKTexture.bees)
    let settingsButton: SKButton = SKButton(texture: SKTexture.settings)
    let evolutionButton: SKButton = SKButton(texture: SKTexture.atom)
    
    private var buttonsCache: Set<SKNode> = []
    private weak var currentHud: SKNode?
    private let sharedHud = SKNode()
    private var nameDecoration: [SKNode] = []
    
    // For syncing the apiary name
    private var cancellables = Set<AnyCancellable>()
    
    convenience override init() {
        self.init(size: .zero)
    }
    
    override init(size: CGSize) {
        super.init(size: size)
        self.isHidden = false
        self.scaleMode = .aspectFit
        setup()
        
        let camera = SKCameraNode()
        camera.position.x = size.width / 2
        camera.position.y = size.height / 2
        self.camera = camera
        addChild(camera)
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlenameChange(_:)),
            name: .didChangeName,
            object: nil
        )
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    func setup() {
        guard size.width > 0, size.height > 0 else { return }
        for node in nameDecoration { node.removeFromParent() }
        nameDecoration.removeAll()
        nameNode.removeFromParent()
        sharedHud.removeFromParent()
        sharedHud.removeAllChildren()
        resources.removeFromParent()
        addChild(resources)
        resources.layout()
        resources.update(animated: false)
        
        // Achievements, tasks, map
        let buttonSize = min(size.height / 7, size.width / 12)
        let spacing = max(4, size.height * 0.015)
        let cornerButtonSize = buttonSize * 1.2
        let margin = max(4, size.height * 0.02)
        let leftColumn = margin + cornerButtonSize / 2
        let rightColumn = size.width - leftColumn
        let leftButtons = [achievementsButton, tasksButton, mapButton]
        for button in [tasksButton, mapButton, settingsButton] {
            button.colorBlendFactor = 0
            button.shader = Self.utilityPaletteShader
            button.alpha = 0.8
        }
        
        // Bee list
        beesButton.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        beesButton.size = CGSize(width: buttonSize, height: buttonSize)
        beesButton.position.x = rightColumn
        beesButton.position.y = resources.calculateAccumulatedFrame().minY - buttonSize / 2 - spacing
        sharedHud.addChild(beesButton)
        
        // Settings
        settingsButton.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        settingsButton.size = CGSize(width: buttonSize, height: buttonSize)
        settingsButton.position.x = rightColumn
        settingsButton.position.y = beesButton.frame.minY - buttonSize / 2 - spacing
        sharedHud.addChild(settingsButton)
        
        // Shop
        let shopButtonSize = cornerButtonSize
        shopButton.anchorPoint = CGPoint(x: 0.5, y: 0.5) // top left
        shopButton.size = CGSize(width: shopButtonSize, height: shopButtonSize)
        shopButton.position.x = leftColumn
        shopButton.position.y = margin + shopButtonSize / 2
        sharedHud.addChild(shopButton)
        
        // Evolution
        evolutionButton.anchorPoint = CGPoint(x: 0.5, y: 0.5) // top left
        evolutionButton.size = CGSize(width: shopButtonSize, height: shopButtonSize)
        evolutionButton.position.x = rightColumn
        evolutionButton.position.y = margin + shopButtonSize / 2
        sharedHud.addChild(evolutionButton)
        
        // Name
        nameNode.size = CGSize(width: min(size.width * 0.3, 260), height: buttonSize)
        nameNode.fontName = "ArialRoundedMTBold"
        
        let maskPath = CGPath(
            roundedRect: CGRect(
                x: nameNode.position.x - nameNode.size.width / 2,
                y: nameNode.position.y - nameNode.size.height / 2,
                width: nameNode.size.width,
                height: nameNode.size.height
            ),
            cornerWidth: 10,
            cornerHeight: 10,
            transform: nil
        )
        let maskNode = SKShapeNode(path: maskPath)
        maskNode.fillColor = .white
        maskNode.strokeColor = .clear
        maskNode.position = .zero

        let cropNode = SKCropNode()
        cropNode.maskNode = maskNode
        cropNode.addChild(nameNode)
        cropNode.position = CGPoint(x: spacing + nameNode.size.width / 2, y: resources.calculateAccumulatedFrame().maxY - nameNode.size.height / 2)

        nameNode.fontColor = UIColor(GameColors.foreground)

        let border = SKShapeNode(path: maskPath)
        border.fillColor = .clear
        border.strokeColor = UIColor(GameColors.insetOutline)
        border.lineWidth = 1.5
        border.position = cropNode.position
        border.zPosition = cropNode.zPosition + 1

        let shadow = SKShapeNode(path: maskPath)
        shadow.fillColor = UIColor(GameColors.panelShadow)
        shadow.position = cropNode.position
        shadow.position.x += 3
        shadow.position.y -= 5
        shadow.zPosition = cropNode.zPosition - 1
        shadow.strokeColor = .clear

        // 4. Add to scene
        addChild(cropNode)
        addChild(shadow)
        addChild(border)
        nameDecoration = [cropNode, shadow, border]
        
#if DEBUG
        for (index, button) in leftButtons.enumerated() {
            button.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            button.size = CGSize(width: buttonSize, height: buttonSize)
            button.position.x = leftColumn
            button.position.y = cropNode.calculateAccumulatedFrame().minY - spacing - buttonSize / 2 - CGFloat(index) * (buttonSize + spacing)
            sharedHud.addChild(button)
        }
#endif
        
        addChild(sharedHud)
    }
    
    private static let utilityPaletteShader: SKShader = {
        func components(_ color: UIColor) -> (Float, Float, Float) {
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            var alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return (Float(red), Float(green), Float(blue))
        }
        let ink = components(UIColor(GameColors.foreground))
        let maple = components(UIColor(GameColors.background))
        let source = """
        void main() {
            vec4 original = SKDefaultShading();
            float luminance = original.a > 0.0 ? original.r / original.a : 0.0;
            float shade = smoothstep(0.35, 0.80, luminance);
            vec3 ink = vec3(inkR, inkG, inkB);
            vec3 maple = vec3(mapleR, mapleG, mapleB);
            gl_FragColor = vec4(mix(ink, maple, shade) * original.a, original.a);
        }
        """
        return SKShader(source: source, uniforms: [
            SKUniform(name: "inkR", float: ink.0),
            SKUniform(name: "inkG", float: ink.1),
            SKUniform(name: "inkB", float: ink.2),
            SKUniform(name: "mapleR", float: maple.0),
            SKUniform(name: "mapleG", float: maple.1),
            SKUniform(name: "mapleB", float: maple.2)
        ])
    }()

    func setButtons (title: String? = nil, _ buttons: SKButton...) {
        setButtons(title: title, buttons)
    }
    
    func setButtons (title: String? = nil, _ buttons: [SKButton]) {
        for child in buttonsCache {
            child.fadeDownAndRemove()
            buttonsCache.remove(child)
        }
        
        /// The y-level where the buttons should be displayed
        let yPosition = size.height / 10
        let safeWidth = size.width - yPosition * 2
        let center = size.width / 2
        /// The calculated max width of the button
        let maxWidth = safeWidth / 7
        /// The width of the button, plus some empty space
        var paddedWidth = safeWidth / CGFloat(buttons.count)
        paddedWidth = min(paddedWidth, maxWidth)
        
        /// The width of the button relative to its padded width
        let buttonSize = paddedWidth * 0.8
        
        for index in 0..<buttons.count {
            let button = buttons[index]
            let inset = CGFloat(index) * paddedWidth
            let offset = paddedWidth * CGFloat(buttons.count-1) / 2
            
            button.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            button.size = CGSize(width: buttonSize, height: buttonSize)
            if button.texture === SKTexture.move || button.texture === SKTexture.info {
                let background = SKSpriteNode(texture: .blankWhite, size: button.size)
                background.zPosition = -1
                button.addChild(background)
            }
            button.position.x = center - offset + inset
            button.position.y = yPosition
            
            buttonsCache.insert(button)
            addChild(button)
            button.fadeUp()
        }
        
        if let title = title {
            let label = SKLabelNode(text: title)
            label.fontName = "ArialRoundedMTBold"
            label.fontColor = .white
            label.fontSize = buttonSize / 4
            
            label.position.x = center
            label.position.y = yPosition + paddedWidth / 2 + label.frame.height / 2
            
            buttonsCache.insert(label)
            addChild(label)
            label.fadeUp()
        }
    }
    
    func showSharedHud() {
        sharedHud.fadeUp()
    }
    
    func hideSharedHud() {
        sharedHud.fadeDown()
    }
    
    /// The label for a structure, located above the buttons. Contains the name, level, etc. of the selected entity.
    private func structureDescriptionNode(_ structure: Structure) -> SKNode {
        let node = SKLabelNode(text: (structure.name ?? "Structure") + "Lvl.\(structure.level)")
        return node
    }
}

// TODO: Reactive programming one day
extension ApiaryOverlay {
    @objc private func handlenameChange(_ notification: Notification) {
        nameNode.text = GameManager.shared.account.name
    }
}
