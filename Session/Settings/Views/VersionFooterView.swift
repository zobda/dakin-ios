// Copyright © 2022 Rangeproof Pty Ltd. All rights reserved.

import SwiftUI
import SessionUIKit

struct VersionFooterView: View {
    let numVersionTapsRequired: Int
    let logoTapCallback: () -> Void
    let versionTapCallback: () -> Void
    
    @State private var versionTapCount = 0
    @State private var lastTapTime = Date()
    
    private var versionText: String {
        // stringlint:ignore_start
        let infoDict = Bundle.main.infoDictionary
        let version = (infoDict?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
        let buildNumber = infoDict?["CFBundleVersion"] as? String
        let commitInfo = infoDict?["GitCommitHash"] as? String
        // stringlint:ignore_end
        
        var components = ["Version \(version)"]
        
        // stringlint:ignore_start
        let buildInfo = [buildNumber, commitInfo]
            .compactMap { $0 }
            .joined(separator: " - ")
        
        if !buildInfo.isEmpty {
            components.append("(\(buildInfo))")
        }
        // stringlint:ignore_end
        
        return components.joined(separator: " ")
    }
    
    init(
        numVersionTapsRequired: Int = 0,
        logoTapCallback: @escaping () -> Void = {},
        versionTapCallback: @escaping () -> Void = {}
    ) {
        self.numVersionTapsRequired = numVersionTapsRequired
        self.logoTapCallback = logoTapCallback
        self.versionTapCallback = versionTapCallback
    }
    
    var body: some View {
        VStack(spacing: Values.mediumSpacing) {
            // Dakin is built on Session; GPLv3 asks that this credit stays visible.
            Text("Based on Session by the Session Technology Foundation · GPLv3")  // stringlint:ignore
                .font(.Body.extraSmallRegular)
                .foregroundColor(themeColor: .textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.layoutDirection, .leftToRight)
            
            Text(versionText)
                .font(.Body.extraSmallRegular)
                .foregroundColor(themeColor: .textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture {
                    handleVersionTap()
                }
        }
        /// Dakin: no fixed height, so the credit line can wrap and stay readable in Arabic and on small phones
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Values.largeSpacing)
        .padding(.vertical, Values.mediumSpacing)
    }
    
    private func handleVersionTap() {
        guard numVersionTapsRequired > 0 else { return }
        
        let now = Date()
        let timeSinceLastTap = now.timeIntervalSince(lastTapTime)
        
        // Reset count if more than 0.5 seconds between taps
        if timeSinceLastTap > 0.5 {
            versionTapCount = 1
        } else {
            versionTapCount += 1
        }
        
        lastTapTime = now
        
        if versionTapCount >= numVersionTapsRequired {
            versionTapCallback()
            versionTapCount = 0
        }
    }
}
