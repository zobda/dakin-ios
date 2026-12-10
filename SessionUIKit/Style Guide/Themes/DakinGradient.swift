// Dakin: the mint gradient used by the main buttons, the + button and outgoing bubbles.

import UIKit
import SwiftUI

public enum DakinGradient {
    // #FFFFFF 0% → #D7FFF0 35% → #5CF2C2 100%
    public static let uiColors: [UIColor] = [
        UIColor(red: 1, green: 1, blue: 1, alpha: 1),
        UIColor(red: 215 / 255, green: 1, blue: 240 / 255, alpha: 1),
        UIColor(red: 92 / 255, green: 242 / 255, blue: 194 / 255, alpha: 1)
    ]
    public static let locations: [NSNumber] = [0, 0.35, 1]

    public static var swiftUI: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color(uiColors[0]), location: 0),
                .init(color: Color(uiColors[1]), location: 0.35),
                .init(color: Color(uiColors[2]), location: 1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public final class DakinGradientView: UIView {
    public override class var layerClass: AnyClass { CAGradientLayer.self }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let gradient = layer as! CAGradientLayer
        gradient.colors = DakinGradient.uiColors.map { $0.cgColor }
        gradient.locations = DakinGradient.locations
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
    }

    required init?(coder: NSCoder) {
        preconditionFailure("Use init(frame:) instead.")
    }
}
