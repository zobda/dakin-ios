// Copyright © 2024 Rangeproof Pty Ltd. All rights reserved.
//
// stringlint:disable

import UIKit
import SwiftUI

// MARK: - UIKit

public enum Fonts {
    /// Dakin's type: IBM Plex Sans Arabic, medium (500) for text and bold (700) for emphasis.
    public static func plex(_ size: CGFloat, bold: Bool) -> UIFont {
        let name: String = (bold ? "IBMPlexSansArabic-Bold" : "IBMPlexSansArabic-Medium")
        return UIFont(name: name, size: size) ?? (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
    }
    
    public static func spaceMono(ofSize size: CGFloat) -> UIFont {
        return UIFont(name: "SpaceMono-Regular", size: size)!
    }
    
    public static func boldSpaceMono(ofSize size: CGFloat) -> UIFont {
        return UIFont(name: "SpaceMono-Bold", size: size)!
    }
}

public extension Fonts {
    enum Headings {
        public static let H1: UIFont = Fonts.plex(CGFloat(36), bold: true)
        public static let H2: UIFont = Fonts.plex(CGFloat(32), bold: true)
        public static let H3: UIFont = Fonts.plex(CGFloat(29), bold: true)
        public static let H4: UIFont = Fonts.plex(CGFloat(26), bold: true)
        public static let H5: UIFont = Fonts.plex(CGFloat(23), bold: true)
        public static let H6: UIFont = Fonts.plex(CGFloat(20), bold: true)
        public static let H7: UIFont = Fonts.plex(CGFloat(18), bold: true)
        public static let H8: UIFont = Fonts.plex(CGFloat(16), bold: true)
        public static let H9: UIFont = Fonts.plex(CGFloat(14), bold: true)
        
        public static func custom(_ size: CGFloat) -> UIFont {
            return Fonts.plex(size, bold: true)
        }
    }
    
    enum Body {
        public static let extraLargeRegular: UIFont = Fonts.plex(CGFloat(18), bold: false)
        public static let largeRegular: UIFont = Fonts.plex(CGFloat(16), bold: false)
        public static let baseRegular: UIFont = Fonts.plex(CGFloat(14), bold: false)
        public static let smallRegular: UIFont = Fonts.plex(CGFloat(12), bold: false)
        public static let extraSmallRegular: UIFont = Fonts.plex(CGFloat(11), bold: false)
        public static let finePrintRegular: UIFont = Fonts.plex(CGFloat(9), bold: false)
        public static let extraLargeBold: UIFont = Fonts.plex(CGFloat(18), bold: true)
        public static let largeBold: UIFont = Fonts.plex(CGFloat(16), bold: true)
        public static let baseBold: UIFont = Fonts.plex(CGFloat(14), bold: true)
        public static let smallBold: UIFont = Fonts.plex(CGFloat(12), bold: true)
        public static let extraSmallBold: UIFont = Fonts.plex(CGFloat(11), bold: true)
        public static let finePrintBold: UIFont = Fonts.plex(CGFloat(9), bold: true)
        
        public static func custom(_ size: CGFloat, bold: Bool = false) -> UIFont {
            switch bold {
                case true: return Fonts.plex(size, bold: true)
                case false: return Fonts.plex(size, bold: false)
            }
        }
    }
    
    enum Display {
        public static let extraLarge: UIFont = Fonts.spaceMono(ofSize: CGFloat(18))
        public static let large: UIFont = Fonts.spaceMono(ofSize: CGFloat(16))
        public static let base: UIFont = Fonts.spaceMono(ofSize: CGFloat(14))
        public static let small: UIFont = Fonts.spaceMono(ofSize: CGFloat(12))
        public static let extraSmall: UIFont = Fonts.spaceMono(ofSize: CGFloat(11))
        public static let finePrint: UIFont = Fonts.spaceMono(ofSize: CGFloat(9))
        
        public static func custom(_ size: CGFloat) -> UIFont {
            return Fonts.spaceMono(ofSize: size)
        }
    }
}

// MARK: - SwiftUI

public extension Font {
    static func spaceMono(size: CGFloat) -> Font {
        return Font.custom("SpaceMono-Regular", size: size)
    }
    
    static func boldSpaceMono(size: CGFloat) -> Font {
        return Font.custom("SpaceMono-Bold", size: size)
    }
    
    static func plex(_ size: CGFloat, bold: Bool) -> Font {
        return Font.custom((bold ? "IBMPlexSansArabic-Bold" : "IBMPlexSansArabic-Medium"), size: size)
    }
    
    static func lucide(size: CGFloat) -> Font {
        return Font.custom("lucide", size: size)
    }
}

public extension Font {
    enum Headings {
        public static let H1: Font = .plex(CGFloat(36), bold: true)
        public static let H2: Font = .plex(CGFloat(32), bold: true)
        public static let H3: Font = .plex(CGFloat(29), bold: true)
        public static let H4: Font = .plex(CGFloat(26), bold: true)
        public static let H5: Font = .plex(CGFloat(23), bold: true)
        public static let H6: Font = .plex(CGFloat(20), bold: true)
        public static let H7: Font = .plex(CGFloat(18), bold: true)
        public static let H8: Font = .plex(CGFloat(16), bold: true)
        public static let H9: Font = .plex(CGFloat(14), bold: true)
        
        public static func custom(_ size: CGFloat) -> Font {
            return .plex(size, bold: true)
        }
    }
    
    enum Body {
        public static let extraLargeRegular: Font = .plex(CGFloat(18), bold: false)
        public static let largeRegular: Font = .plex(CGFloat(16), bold: false)
        public static let baseRegular: Font = .plex(CGFloat(14), bold: false)
        public static let smallRegular: Font = .plex(CGFloat(12), bold: false)
        public static let extraSmallRegular: Font = .plex(CGFloat(11), bold: false)
        public static let finePrintRegular: Font = .plex(CGFloat(9), bold: false)
        public static let extraLargeBold: Font = .plex(CGFloat(18), bold: true)
        public static let largeBold: Font = .plex(CGFloat(16), bold: true)
        public static let baseBold: Font = .plex(CGFloat(14), bold: true)
        public static let smallBold: Font = .plex(CGFloat(12), bold: true)
        public static let extraSmallBold: Font = .plex(CGFloat(11), bold: true)
        public static let finePrintBold: Font = .plex(CGFloat(9), bold: true)
        
        public static func custom(_ size: CGFloat, bold: Bool = false) -> Font {
            return .plex(size, bold: bold)
        }
    }
    
    enum Display {
        public static let extraLarge: Font = .spaceMono(size: CGFloat(18))
        public static let large: Font = .spaceMono(size: CGFloat(16))
        public static let base: Font = .spaceMono(size: CGFloat(14))
        public static let small: Font = .spaceMono(size: CGFloat(12))
        public static let extraSmall: Font = .spaceMono(size: CGFloat(11))
        public static let finePrint: Font = .spaceMono(size: CGFloat(9))
        
        public static func custom(_ size: CGFloat) -> Font {
            return .spaceMono(size: size)
        }
    }
}
