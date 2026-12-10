// Dakin: the light mint gradient (main buttons, outgoing bubbles) and the
// brand gradient (logo, icon, the + button).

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

    // Brand: horizontal #5CF2C2 → #0EA37A
    public static let brandColors: [UIColor] = [
        UIColor(red: 92 / 255, green: 242 / 255, blue: 194 / 255, alpha: 1),
        UIColor(red: 14 / 255, green: 163 / 255, blue: 122 / 255, alpha: 1)
    ]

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

    public init(frame: CGRect, brand: Bool) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let gradient = layer as! CAGradientLayer
        if brand {
            gradient.colors = DakinGradient.brandColors.map { $0.cgColor }
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
        } else {
            gradient.colors = DakinGradient.uiColors.map { $0.cgColor }
            gradient.locations = DakinGradient.locations
            gradient.startPoint = CGPoint(x: 0, y: 0)
            gradient.endPoint = CGPoint(x: 1, y: 1)
        }
    }

    public override convenience init(frame: CGRect) {
        self.init(frame: frame, brand: false)
    }

    required init?(coder: NSCoder) {
        preconditionFailure("Use init(frame:) instead.")
    }
}
