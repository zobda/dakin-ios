// Copyright © 2024 Rangeproof Pty Ltd. All rights reserved.

import SwiftUI
import SessionUIKit
import SessionMessagingKit
import SessionUtilitiesKit
import SignalUtilitiesKit
import SessionNetworkingKit

struct NewMessageScreen: View {
    @EnvironmentObject var host: HostWrapper
    private let dependencies: Dependencies
    
    @State var tabIndex = 0
    @State private var accountIdOrONS: String
    @State private var errorString: String? = nil
    
    init(accountId: String = "", using dependencies: Dependencies) {
        self.dependencies = dependencies
        self.accountIdOrONS = accountId
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(
                spacing: 0
            ){
                CustomTopTabBar(
                    tabIndex: $tabIndex,
                    tabTitles: [
                        "accountIdEnter".localized(),
                        "qrScan".localized()
                    ]
                ).frame(maxWidth: .infinity)
                    
                if tabIndex == 0 {
                    EnterAccountIdScreen(
                        accountIdOrONS: $accountIdOrONS,
                        error: $errorString, 
                        continueAction: continueWithAccountIdOrONS
                    )
                }
                else {
                    ScanQRCodeScreen(
                        $accountIdOrONS,
                        error: $errorString,
                        continueAction: continueWithAccountIdFromQRCode,
                        using: dependencies
                    )
                }
            }
        }
        .backgroundColor(themeColor: .backgroundSecondary)
    }
    
    fileprivate func startNewPrivateChatIfPossible(with sessionId: String, onError: (() -> ())?) {
        if DakinAPI.isNumber(sessionId) {
            return startNewDM(withDakinNumber: sessionId, onError: onError)
        }
        
        if !KeyPair.isValidHexEncodedPublicKey(candidate: sessionId) {
            errorString = "qrNotAccountId".localized()
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                onError?()
            }
        }
        else {
            startNewDM(with: sessionId)
        }
    }
    
    func continueWithAccountIdFromQRCode(onSuccess: (() -> ())?, onError: (() -> ())?) {
        startNewPrivateChatIfPossible(with: accountIdOrONS, onError: onError)
    }
    
    func continueWithAccountIdOrONS() {
        let maybeSessionId: SessionId? = try? SessionId(from: accountIdOrONS)
        
        if KeyPair.isValidHexEncodedPublicKey(candidate: accountIdOrONS) {
            switch maybeSessionId?.prefix {
                case .standard:
                    startNewDM(with: accountIdOrONS)
                    
                default:
                    errorString = "accountIdErrorInvalid".localized()
            }
            return
        }
        
        // Dakin: a six-digit number is looked up on the Dakin server
        if DakinAPI.isNumber(accountIdOrONS) {
            return startNewDM(withDakinNumber: accountIdOrONS, onError: nil)
        }
        
        // This could be an ONS name
        ModalActivityIndicatorViewController
            .present(fromViewController: self.host.controller?.navigationController!, canCancel: false) { [dependencies] modalActivityIndicator in
                Task { [accountIdOrONS, dependencies] in
                    do {
                        let sessionIdHexString: String = try await Network.StorageServer.getSessionID(
                            for: accountIdOrONS,
                            using: dependencies
                        )
                        
                        await MainActor.run {
                            modalActivityIndicator.dismiss {
                                self.startNewDM(with: sessionIdHexString)
                            }
                        }
                    }
                    catch {
                        await MainActor.run {
                            modalActivityIndicator.dismiss {
                                let message: String = {
                                    switch error {
                                        case StorageServerError.onsNotFound:
                                            return "onsErrorNotRecognized".localized()
                                        default:
                                            return "onsErrorUnableToSearch".localized()
                                    }
                                }()
                                
                                self.errorString = message
                            }
                        }
                    }
                }
        }
    }
    
    private func startNewDM(withDakinNumber number: String, onError: (() -> ())?) {
        guard let navigationController = self.host.controller?.navigationController else { return }
        
        ModalActivityIndicatorViewController
            .present(fromViewController: navigationController, canCancel: false) { [dependencies] modalActivityIndicator in
                Task {
                    let result: Result<String, Error> = await Result(catching: {
                        try await DakinAPI.lookup(number, using: dependencies).sessionId
                    })
                    
                    await MainActor.run {
                        modalActivityIndicator.dismiss {
                            switch result {
                                case .success(let sessionId) where KeyPair.isValidHexEncodedPublicKey(candidate: sessionId):
                                    self.startNewDM(with: sessionId)
                                    
                                case .failure(let error as DakinAPI.Failure) where error.code == "not_found":
                                    self.errorString = "dakinNumberNotFound".localized()
                                    onError?()
                                    
                                default:
                                    self.errorString = "dakinNumberError".localized()
                                    onError?()
                            }
                        }
                    }
                }
            }
    }
    
    @MainActor private func startNewDM(with sessionId: String) {
        Task.detached(priority: .userInitiated) { [dependencies] in
            await dependencies[singleton: .app].presentConversationCreatingIfNeeded(
                for: sessionId,
                variant: .contact,
                action: .compose,
                dismissing: self.host.controller,
                animated: false
            )
        }
    }
}

struct EnterAccountIdScreen: View {
    @Binding var accountIdOrONS: String
    @Binding var error: String?
    var continueAction: () -> ()
    
    var body: some View {
        VStack(
            alignment: .center,
            spacing: Values.mediumSpacing
        ) {
            SessionTextField(
                $accountIdOrONS,
                placeholder: "accountIdOrOnsEnter".localized(),
                error: $error, 
                accessibility: Accessibility(
                    identifier: "Session id input box",
                    label: "Session id input box"
                ),
                explanationView:  {
                    ZStack {
                        (Text("messageNewDescriptionMobile".localized()) + Text(Image(systemName: "questionmark.circle")))
                            .font(.system(size: Values.verySmallFontSize))
                            .foregroundColor(themeColor: .textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .accessibility(
                        Accessibility(
                            identifier: "Help desk link",
                            label: "Help desk link"
                        )
                    )
                    .padding(.horizontal, Values.smallSpacing)
                    .padding(.top, Values.smallSpacing)
                    .onTapGesture {
                        /// The same destination Android and Desktop send this button to
                        /// (`NewMessageViewModel.kt:53`, `HelpDeskButton.tsx:22`)
                        if let url: URL = URL(string: "https://getsession.org/account-ids") {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            )
            
            Spacer()
            
            if !accountIdOrONS.isEmpty {
                Button {
                    continueAction()
                } label: {
                    Text("next".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_text)
                        .frame(
                            maxWidth: 160,
                            maxHeight: Values.largeButtonHeight,
                            alignment: .center
                        )
                        .overlay(
                            Capsule()
                                .stroke(themeColor: .sessionButton_border)
                        )
                }
                .accessibility(
                    Accessibility(
                        identifier: "Next",
                        label: "Next"
                    )
                )
                .padding(.horizontal, Values.massiveSpacing)
            }
        }
        .padding(.all, Values.largeSpacing)
    }
}

#Preview {
    NewMessageScreen(using: Dependencies.createEmpty())
}
