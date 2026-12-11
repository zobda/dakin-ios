// Copyright © 2024 Rangeproof Pty Ltd. All rights reserved.

import SwiftUI
import SessionUIKit
import SignalUtilitiesKit
import SessionUtilitiesKit
import AVFoundation

struct QRCodeScreen: View {
    @EnvironmentObject var host: HostWrapper
    let dependencies: Dependencies
    
    @State var tabIndex = 0
    @State private var accountId: String = ""
    @State private var errorString: String? = nil
    
    init(using dependencies: Dependencies) {
        self.dependencies = dependencies
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(
                spacing: 0
            ){
                CustomTopTabBar(
                    tabIndex: $tabIndex,
                    tabTitles: [
                        "view".localized(),
                        "scan".localized()
                    ]
                ).frame(maxWidth: .infinity)
                    
                if tabIndex == 0 {
                    MyQRCodeScreen(using: dependencies)
                }
                else {
                    ScanQRCodeScreen(
                        $accountId,
                        error: $errorString,
                        continueAction: continueWithAccountId,
                        using: dependencies
                    )
                }
            }
        }
        .backgroundColor(themeColor: .backgroundPrimary)
    }
    
    fileprivate func startNewPrivateChatIfPossible(with hexEncodedPublicKey: String, onError: (() -> ())?) {
        if !KeyPair.isValidHexEncodedPublicKey(candidate: hexEncodedPublicKey) {
            errorString = "qrNotAccountId".localized()
        }
        else {
            Task.detached(priority: .userInitiated) {
                await dependencies[singleton: .app].presentConversationCreatingIfNeeded(
                    for: hexEncodedPublicKey,
                    variant: .contact,
                    action: .compose,
                    dismissing: self.host.controller,
                    animated: false
                )
            }
        }
    }
    
    func continueWithAccountId(onSuccess: (() -> ())?, onError: (() -> ())?) {
        let hexEncodedPublicKey = accountId
        
        /// Dakin: a scanned six-digit number is turned into its Account ID by the Dakin server first
        guard DakinAPI.isNumber(hexEncodedPublicKey) else {
            return startNewPrivateChatIfPossible(with: hexEncodedPublicKey, onError: onError)
        }
        
        Task {
            let result: Result<String, Error> = await Result(catching: {
                try await DakinAPI.lookup(hexEncodedPublicKey, using: dependencies).sessionId
            })
            
            await MainActor.run {
                switch result {
                    case .success(let sessionId): startNewPrivateChatIfPossible(with: sessionId, onError: onError)
                    case .failure(let error as DakinAPI.Failure) where error.code == "not_found":
                        errorString = "dakinNumberNotFound".localized()
                        onError?()
                    case .failure:
                        errorString = "dakinNumberError".localized()
                        onError?()
                }
            }
        }
    }
}

struct MyQRCodeScreen: View {
    let dependencies: Dependencies
    
    init(using dependencies: Dependencies) {
        self.dependencies = dependencies
    }
    
    var body: some View{
        VStack(
            spacing: Values.mediumSpacing
        ) {
            QRCodeView(
                string: DakinNumberStore.shareableId(using: dependencies),
                hasBackground: false,
                logo: "SessionWhite40", // stringlint:ignore
                themeStyle: ThemeManager.currentTheme.interfaceStyle
            )
            .accessibility(
                Accessibility(
                    identifier: "QR code",
                    label: "QR code"
                )
            )
            .aspectRatio(1, contentMode: .fit)
            
            Text("accountIdYoursDescription".localized())
                .font(.system(size: Values.verySmallFontSize))
                .foregroundColor(themeColor: .textSecondary)
                .multilineTextAlignment(.center)
            
            Spacer()
        }
        .padding(.horizontal, Values.mediumSpacing)
        .padding(.all, Values.veryLargeSpacing)
    }
}

#Preview {
    QRCodeScreen(using: Dependencies.createEmpty())
}
