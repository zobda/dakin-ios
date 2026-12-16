// Copyright © 2023 Rangeproof Pty Ltd. All rights reserved.

import SwiftUI
import Combine
import SessionUIKit
import SignalUtilitiesKit
import SessionUtilitiesKit

#if DEBUG
/// Dakin: `-DakinAutoPilot` walks a fresh install to Settings so CI can screenshot it (debug builds only)
let dakinAutoPilot: Bool = ProcessInfo.processInfo.arguments.contains("-DakinAutoPilot")
/// `-DakinAutoLogin <number>` signs in with that number instead; `-DakinAutoPlan special` picks the special plan
let dakinAutoLogin: String? = dakinAutoArgument("-DakinAutoLogin")
let dakinAutoSpecial: Bool = (dakinAutoArgument("-DakinAutoPlan") == "special")

private func dakinAutoArgument(_ name: String) -> String? {
    let arguments: [String] = ProcessInfo.processInfo.arguments
    guard let index: Int = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }

    return arguments[index + 1]
}
#else
let dakinAutoPilot: Bool = false
let dakinAutoLogin: String? = nil
let dakinAutoSpecial: Bool = false
#endif

struct LandingScreen: View {
    public class ViewModel {
        fileprivate let dependencies: Dependencies
        private let onOnboardingComplete: () -> ()
        private var onboardingStateObservationTask: Task<Void, Never>?
        
        init(onOnboardingComplete: @escaping () -> Void, using dependencies: Dependencies) {
            self.dependencies = dependencies
            self.onOnboardingComplete = onOnboardingComplete
        }
        
        func setupFor(flow: Onboarding.Flow) async {
            /// Reset the Onboarding cache to create a new user (in case the user previously went back)
            let onboarding: Onboarding.Manager = Onboarding.Manager(flow: flow, using: dependencies)
            try? await onboarding.loadInitialState()
            dependencies.set(singleton: .onboarding, to: onboarding)
            
            /// Once the onboarding process is complete we need to call `onOnboardingComplete`
            onboardingStateObservationTask?.cancel()
            onboardingStateObservationTask = Task { [weak self, dependencies] in
                if let _ = await dependencies[singleton: .onboarding].state.first(where: { $0 == .completed }) {
                    self?.onOnboardingComplete()
                }
            }
        }
    }
    
    @EnvironmentObject var host: HostWrapper
    private let viewModel: ViewModel
    
    public init(using dependencies: Dependencies, onOnboardingComplete: @escaping () -> ()) {
        self.viewModel = ViewModel(
            onOnboardingComplete: onOnboardingComplete,
            using: dependencies
        )
    }

    var body: some View {
        ZStack(alignment: .center) {
            ThemeColor(.backgroundPrimary).ignoresSafeArea()
            
            VStack(
                alignment: .center,
                spacing: 0
            ) {
                Spacer(minLength: 0)
                
                Text("dakinWelcomeTitle".localized())
                    .bold()
                    .font(.system(size: Values.veryLargeFontSize))
                    .foregroundColor(themeColor: .textPrimary)
                
                Spacer(minLength: 0)
                    .frame(maxHeight: 2 * Values.mediumSpacing)
                
                FakeChat(using: viewModel.dependencies)
                
                Spacer(minLength: 0)
                    .frame(maxHeight: Values.massiveSpacing)
                
                Spacer(minLength: 0)
            }
            .padding(.vertical, Values.mediumSpacing)
            .padding(.bottom, 4 * Values.largeButtonHeight)
            
            VStack(
                alignment: .center,
                spacing: Values.mediumSpacing
            ) {
                Spacer()
                
                Button {
                    register()
                } label: {
                    Text("onboardingAccountCreate".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_primaryFilledText)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: Values.largeButtonHeight,
                            alignment: .center
                        )
                        .backgroundColor(themeColor: .sessionButton_primaryFilledBackground)
                        .cornerRadius(Values.largeButtonHeight / 2)
                }
                .accessibility(
                    Accessibility(
                        identifier: "Create account button",
                        label: "Create account button"
                    )
                )
                .padding(.horizontal, Values.massiveSpacing)
                
                Button {
                    restore()
                } label: {
                    Text("onboardingAccountExists".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_text)
                        .frame(
                            maxWidth: .infinity,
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
                        identifier: "Restore your session button",
                        label: "Restore your session button"
                    )
                )
                .padding(.horizontal, Values.massiveSpacing)
                
                Button {
                    browseAsGuest()
                } label: {
                    Text("dakinGuest".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .accessibility(Accessibility(identifier: "Browse as guest button", label: "Browse as guest button"))
                .padding(.horizontal, Values.massiveSpacing)
                
                Button {
                    openLegalUrl()
                } label: {
                    let attributedText: ThemedAttributedString = "onboardingTosPrivacy"
                        .localizedFormatted(baseFont: .systemFont(ofSize: Values.verySmallFontSize))
                    AttributedText(attributedText)
                        .font(.system(size: Values.verySmallFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                }
                .accessibility(
                    Accessibility(
                        identifier: "Open URL"
                    )
                )
                .padding(.horizontal, Values.massiveSpacing)
            }
        }
        .onAppear { dakinAutoStep(after: 12) { (dakinAutoLogin != nil ? restore() : register()) } }
    }
    
    /// Dakin: phone, code, name, plan, number and email, payment, sign-in code, done
    private func register() {
        DakinSignup.current = DakinSignup()
        Task(priority: .userInitiated) {
            await viewModel.setupFor(flow: .register)
            await MainActor.run {
                dakinPush(DakinPhoneScreen(dependencies: viewModel.dependencies), from: host)
            }
        }
    }
    
    /// Dakin: the six-digit number and the sign-in code replace Session's recovery password here
    private func restore() {
        DakinSignup.current = DakinSignup()
        dakinPush(
            DakinLoginScreen(dependencies: viewModel.dependencies) { [viewModel] flow in
                await viewModel.setupFor(flow: flow)
            },
            from: host
        )
    }
    
    private func browseAsGuest() {
        dakinPush(DakinGuestScreen(onRegister: register), from: host)
    }
    
    private func openLegalUrl() {
        let modal: ModalHostingViewController = ModalHostingViewController(
            modal: MutipleLinksModal(
                links: [
                    Constants.urls.termsOfService,
                    Constants.urls.privacyPolicy
                ],
                openURL: { [dependencies = viewModel.dependencies] url in
                    dependencies[singleton: .appContext].openUrl(url)
                }
            )
        )
        self.host.controller?.present(modal, animated: true)
    }
}

struct ChatBubble: View {
    let text: String
    let outgoing: Bool
    
    var body: some View {
        Text(text)
            .foregroundColor(themeColor: (outgoing ? .messageBubble_outgoingText : .messageBubble_incomingText))
            .font(.system(size: 16))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.all, 12)
            .backgroundColor(themeColor: (outgoing ?
                .messageBubble_outgoingBackground :
                .messageBubble_incomingBackground)
            )
            .cornerRadius(13)
            .frame(
                maxWidth: 230,
                alignment: (outgoing ? .trailing : .leading)
            )
    }
}

struct FakeChat: View {
    @State var numberOfBubblesShown: Int = 0
    private let dependencies: Dependencies
    
    public init(using dependencies: Dependencies) {
        self.dependencies = dependencies
    }
    
    /// Dakin: what the app does, as a short chat
    let chatBubbles: [ChatBubble] = [
        ChatBubble(text: "dakinBubble1".localized(), outgoing: false),
        ChatBubble(text: "dakinBubble2".localized(), outgoing: true),
        ChatBubble(text: "dakinBubble3".localized(), outgoing: false),
        ChatBubble(text: "dakinBubble4".localized(), outgoing: false),
        ChatBubble(text: "dakinBubble5".localized(), outgoing: true),
        ChatBubble(text: "dakinBubble6".localized(), outgoing: false),
        ChatBubble(text: "dakinBubble7".localized(), outgoing: false)
    ]
    
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(
                alignment: .leading,
                spacing: 18
            ) {
                ForEach(
                    0...(chatBubbles.count - 1),
                    id: \.self
                ) { index in
                    let chatBubble: ChatBubble = chatBubbles[index]
                    let bubble = chatBubble
                        .frame(
                            maxWidth: .infinity,
                            alignment: chatBubble.outgoing ? .trailing : .leading
                        )
                    if index < numberOfBubblesShown {
                        bubble
                            .transition(
                                AnyTransition
                                    .move(edge: .bottom)
                                    .combined(with:.opacity.animation(.easeIn(duration: 0.68)))
                            )
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(
                height: 360,
                alignment: .bottom
            )
            .padding(.horizontal, 36)
        }
        .clipped()
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            guard numberOfBubblesShown < chatBubbles.count else { return }
            
            Timer.scheduledTimerOnMainThread(withTimeInterval: 0.2, repeats: false) { _ in
                withAnimation(.spring().speed(0.68)) {
                    numberOfBubblesShown = 1
                }
                Timer.scheduledTimerOnMainThread(withTimeInterval: 1.2, repeats: true) { timer in
                    withAnimation(.spring().speed(0.68)) {
                        numberOfBubblesShown += 1
                        if numberOfBubblesShown >= chatBubbles.count {
                            timer.invalidate()
                        }
                    }
                }
            }
        }
    }
}

struct LandingView_Previews: PreviewProvider {
    static var previews: some View {
        LandingScreen(using: Dependencies.createEmpty(), onOnboardingComplete: {})
    }
}
