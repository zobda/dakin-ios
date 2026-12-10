// Copyright © 2025 Rangeproof Pty Ltd. All rights reserved.

import SwiftUI

public struct SessionProBadge_SwiftUI: View {
    private let size: SessionProBadge.Size
    private let themeBackgroundColor: ThemeValue
    
    public init(size: SessionProBadge.Size, themeBackgroundColor: ThemeValue = .primary) {
        self.size = size
        self.themeBackgroundColor = themeBackgroundColor
    }
    
    /// Dakin has no Pro, so the badge is never drawn, not even for Session users who have it.
    public var body: some View { EmptyView() }

    private var sessionBody: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size.cornerRadius)
                .fill(themeColor: themeBackgroundColor)
            
            Image("session_pro")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size.proFontWidth, height: size.proFontHeight)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibility(
            Accessibility(
                identifier: SessionProBadge.AccessibilityIdentifier.icon,
                label: SessionProBadge.accessibilityLabel
            )
        )
    }
}
