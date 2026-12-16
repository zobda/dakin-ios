// Copyright © 2026 Dakin. GPLv3, based on Session by the Session Technology Foundation.
//
// Dakin's sign-up steps, built from Session's own onboarding pieces (same fonts, fields, buttons,
// spacing and push transitions): phone, code, name (Session's screen), plan, number and email,
// payment, sign-in code, done. Also sign-in with number + code, and browsing as a guest.

import SwiftUI
import SessionUIKit
import SessionMessagingKit
import SignalUtilitiesKit
import SessionUtilitiesKit

// MARK: - State

/// What the member has chosen so far; one sign-up at a time
final class DakinSignup {
    enum Plan: String {
        case random
        case special
    }

    static var current: DakinSignup = DakinSignup()

    var displayName: String = ""
    var plan: Plan = .random
    var number: String = ""
    var email: String = ""
    var domain: String = ""
    var price: Int? = nil
    var useFaceID: Bool = false
    /// Set when the member forgot their sign-in code: the number moves to a new key
    var recoverNumber: String? = nil

    var fullEmail: String { "\(email)@\(domain)" }
}

/// Debug-only: walks each step on its own so CI can screenshot it
func dakinAutoStep(after seconds: Double = 8, _ action: @escaping () -> Void) {
    guard dakinAutoPilot else { return }

    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action)
}

@MainActor func dakinPush<V: View>(_ view: V, from host: HostWrapper) {
    let viewController: SessionHostingViewController = SessionHostingViewController(rootView: view)
    viewController.setUpNavBarSessionIcon()
    host.controller?.navigationController?.pushViewController(viewController, animated: true)
}

func dakinMessage(for error: Error) -> String {
    switch (error as? DakinAPI.Failure)?.code {
        case "limit": return "dakinErrorLimit".localized()
        case "wrong_code": return "dakinCodeWrong".localized()
        case "expired": return "dakinCodeExpired".localized()
        case "unavailable": return "dakinNumberTaken".localized()
        case "email_unavailable": return "dakinEmailTaken".localized()
        case "wrong": return "dakinLoginWrong".localized()
        case "locked": return "dakinLoginLocked".localized()
        default: return "dakinNumberError".localized()
    }
}

/// Digits typed with an Arabic keyboard become ASCII digits
func dakinDigits(_ text: String) -> String {
    String(text.compactMap { character -> Character? in
        guard let value: Int = character.wholeNumberValue else { return nil }

        return Character("\(value)")
    })
}

// MARK: - Step layout

/// The layout of Session's onboarding screens: title, explanation, content, and the button at the bottom
struct DakinStep<Content: View>: View {
    let title: String
    let explanation: String
    let buttonTitle: String
    let isEnabled: Bool
    let isBusy: Bool
    let error: String?
    let action: () -> Void
    let content: Content

    init(
        title: String,
        explanation: String,
        buttonTitle: String,
        isEnabled: Bool = true,
        isBusy: Bool = false,
        error: String? = nil,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.explanation = explanation
        self.buttonTitle = buttonTitle
        self.isEnabled = isEnabled
        self.isBusy = isBusy
        self.error = error
        self.action = action
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .center) {
            ThemeColor(.backgroundPrimary).ignoresSafeArea()

            GeometryReader { geometry in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer(minLength: 0)

                        Text(title)
                            .bold()
                            .font(.system(size: Values.veryLargeFontSize))
                            .foregroundColor(themeColor: .textPrimary)
                            .fixedSize(horizontal: false, vertical: true)

                        if !explanation.isEmpty {
                            Spacer(minLength: 0)
                                .frame(maxHeight: 2 * Values.mediumSpacing)

                            Text(explanation)
                                .font(.system(size: Values.smallFontSize))
                                .foregroundColor(themeColor: .textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 0)
                            .frame(maxHeight: 2 * Values.mediumSpacing)

                        content

                        if let error: String = error, !error.isEmpty {
                            Text(error)
                                .bold()
                                .font(.system(size: Values.smallFontSize))
                                .foregroundColor(themeColor: .danger)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, Values.mediumSpacing)
                        }

                        Spacer(minLength: 0)
                            .frame(maxHeight: Values.massiveSpacing)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Values.veryLargeSpacing)
                    .padding(.top, Values.mediumSpacing)
                    .padding(.bottom, Values.largeButtonHeight + 2 * Values.mediumSpacing)
                    .frame(minHeight: geometry.size.height)
                }
            }

            VStack {
                Spacer(minLength: 0)

                Button {
                    guard isEnabled && !isBusy else { return }

                    action()
                } label: {
                    ZStack {
                        if isBusy {
                            ProgressView()
                        }
                        else {
                            Text(buttonTitle)
                                .bold()
                                .font(.system(size: Values.smallFontSize))
                                .foregroundColor(themeColor: .sessionButton_text)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: Values.largeButtonHeight, alignment: .center)
                    .overlay(
                        Capsule()
                            .stroke(themeColor: .sessionButton_border)
                    )
                }
                .opacity(isEnabled ? 1 : 0.5)
                .accessibility(Accessibility(identifier: "Continue", label: buttonTitle))
                .padding(.horizontal, Values.massiveSpacing)
            }
            .padding(.vertical, Values.mediumSpacing)
        }
    }
}

/// Session's text field styling with the input hidden, for the sign-in code
struct DakinSecureField: View {
    @Binding var text: String
    let placeholder: String
    let isError: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: Values.smallFontSize))
                    .foregroundColor(themeColor: .textSecondary)
                    .allowsHitTesting(false)
            }

            SecureField("", text: $text)
                .font(.system(size: Values.smallFontSize))
                .foregroundColor(themeColor: .textPrimary)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
        }
        .padding(.horizontal, Values.mediumSpacing)
        .padding(.vertical, Values.smallSpacing)
        .frame(maxWidth: .infinity, minHeight: 45)
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(themeColor: isError ? .danger : .borderSeparator)
        )
    }
}

/// Session's option card (from its notification-mode screen) with a radio button
struct DakinOptionView: View {
    let title: String
    let explanation: String
    let note: String?
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: Values.largeSpacing) {
            VStack(alignment: .leading, spacing: Values.smallSpacing) {
                Text(title)
                    .bold()
                    .font(.system(size: Values.mediumFontSize))
                    .foregroundColor(themeColor: .textPrimary)

                Text(explanation)
                    .font(.system(size: Values.verySmallFontSize))
                    .foregroundColor(themeColor: .textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let note: String = note {
                    Text(note)
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_text)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.all, Values.mediumSpacing)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(themeColor: .borderSeparator)
            )

            DakinRadio(isSelected: isSelected)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct DakinRadio: View {
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .center) {
            Circle()
                .stroke(themeColor: .textPrimary)
                .frame(width: 22, height: 22)

            if isSelected {
                Circle()
                    .fill(themeColor: .primary)
                    .frame(width: 17, height: 17)
            }
        }
    }
}

/// Numbers and emails always read left to right, inside right-to-left screens
struct DakinLTRText: View {
    let text: String
    let size: CGFloat
    var isBold: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: (isBold ? .semibold : .regular)).monospacedDigit())
            .foregroundColor(themeColor: .textPrimary)
            .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - 2. Phone

struct DakinPhoneScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var phone: String = ""
    @State private var error: String? = nil
    @State private var isBusy: Bool = false

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var body: some View {
        DakinStep(
            title: "dakinPhoneTitle".localized(),
            explanation: "dakinPhoneDescription".localized(),
            buttonTitle: "dakinPhoneSend".localized(),
            isBusy: isBusy,
            action: send
        ) {
            SessionTextField(
                $phone,
                placeholder: "05XXXXXXXX",  // stringlint:ignore
                error: $error,
                accessibility: Accessibility(identifier: "Phone number", label: "Phone number")
            )
            .keyboardType(.phonePad)
            .environment(\.layoutDirection, .leftToRight)
        }
        .onAppear {
            dakinAutoStep {
                phone = "0500000000"  // stringlint:ignore
                send()
            }
        }
    }

    /// Saudi numbers can be typed the usual way (05…); others start with + or 00
    static func normalized(_ text: String) -> String? {
        let digits: String = dakinDigits(text)
        let trimmed: String = text.trimmingCharacters(in: .whitespaces)
        let result: String = {
            if trimmed.hasPrefix("+") { return "+\(digits)" }
            if digits.hasPrefix("00") { return "+\(digits.dropFirst(2))" }
            if digits.count == 10 && digits.hasPrefix("05") { return "+966\(digits.dropFirst())" }
            if digits.count == 9 && digits.hasPrefix("5") { return "+966\(digits)" }
            if digits.hasPrefix("966") { return "+\(digits)" }
            return ""
        }()

        return (result.range(of: "^\\+[1-9][0-9]{7,14}$", options: .regularExpression) != nil ? result : nil)  // stringlint:ignore
    }

    private func send() {
        guard let normalized: String = Self.normalized(phone) else {
            error = "dakinPhoneInvalid".localized()
            return
        }

        isBusy = true
        Task {
            do {
                try await DakinAPI.sendPhoneCode(normalized, using: dependencies)
                await MainActor.run {
                    isBusy = false
                    dakinPush(DakinCodeScreen(dependencies: dependencies), from: host)
                }
            }
            catch {
                await MainActor.run {
                    isBusy = false
                    self.error = dakinMessage(for: error)
                }
            }
        }
    }
}

// MARK: - 3. Code

struct DakinCodeScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var code: String = ""
    @State private var error: String? = nil
    @State private var isBusy: Bool = false

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var body: some View {
        DakinStep(
            title: "dakinCodeTitle".localized(),
            explanation: "dakinCodeDescription".localized(),
            buttonTitle: "dakinCodeVerify".localized(),
            isBusy: isBusy,
            action: verify
        ) {
            SessionTextField(
                $code,
                placeholder: "000000",  // stringlint:ignore
                error: $error,
                accessibility: Accessibility(identifier: "Code", label: "Code")
            )
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .environment(\.layoutDirection, .leftToRight)
        }
        .onAppear {
            dakinAutoStep {
                code = "123456"  // stringlint:ignore
                verify()
            }
        }
    }

    private func verify() {
        let code: String = dakinDigits(self.code)
        guard code.count == 6 else {
            error = "dakinCodeInvalid".localized()
            return
        }

        isBusy = true
        Task {
            do {
                if let number: String = DakinSignup.current.recoverNumber {
                    try await DakinAPI.verifyRecoveryCode(number: number, code: code, using: dependencies)
                }
                else {
                    try await DakinAPI.verifyPhoneCode(code, using: dependencies)
                }

                await MainActor.run {
                    isBusy = false

                    if DakinSignup.current.recoverNumber != nil {
                        dakinPush(DakinPinScreen(dependencies: dependencies), from: host)
                    }
                    else {
                        dakinPush(DisplayNameScreen(flow: .register, using: dependencies), from: host)
                    }
                }
            }
            catch {
                await MainActor.run {
                    isBusy = false
                    self.error = dakinMessage(for: error)
                }
            }
        }
    }
}

// MARK: - 5. Plan

struct DakinPlanScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var plan: DakinSignup.Plan = .random

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var body: some View {
        DakinStep(
            title: "dakinPlanTitle".localized(),
            explanation: "dakinPlanDescription".localized(),
            buttonTitle: "next".localized(),
            action: next
        ) {
            VStack(spacing: Values.mediumSpacing) {
                DakinOptionView(
                    title: "dakinPlanRandom".localized(),
                    explanation: "dakinPlanRandomDescription".localized(),
                    note: "dakinPrice".put(key: "amount", value: 15).localized(),
                    isSelected: plan == .random,
                    onTap: { plan = .random }
                )

                DakinOptionView(
                    title: "dakinPlanSpecial".localized(),
                    explanation: "dakinPlanSpecialDescription".localized(),
                    note: "dakinPriceLater".localized(),
                    isSelected: plan == .special,
                    onTap: { plan = .special }
                )
            }
        }
        .onAppear {
            if dakinAutoSpecial { dakinAutoStep(after: 2) { plan = .special } }
            dakinAutoStep { next() }
        }
    }

    private func next() {
        DakinSignup.current.plan = plan

        switch plan {
            case .random: dakinPush(DakinRandomNumberScreen(dependencies: dependencies), from: host)
            case .special: dakinPush(DakinSpecialScreen(dependencies: dependencies), from: host)
        }
    }
}

// MARK: - 6. Random number and email

struct DakinRandomNumberScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var offer: DakinAPI.Offer? = nil
    @State private var selected: String? = nil
    @State private var error: String? = nil

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var body: some View {
        DakinStep(
            title: "dakinNumberTitle".localized(),
            explanation: "dakinNumberRandomDescription".localized(),
            buttonTitle: "next".localized(),
            isEnabled: selected != nil,
            isBusy: offer == nil && error == nil,
            error: error,
            action: next
        ) {
            if let offer: DakinAPI.Offer = offer {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(offer.numbers, id: \.self) { number in
                        HStack {
                            DakinLTRText(text: number, size: Values.largeFontSize, isBold: true)

                            Spacer()

                            DakinRadio(isSelected: selected == number)
                        }
                        .padding(.vertical, Values.smallSpacing)
                        .contentShape(Rectangle())
                        .onTapGesture { selected = number }

                        Line(color: .borderSeparator)
                    }

                    Text("dakinEmailYours".localized())
                        .font(.system(size: Values.verySmallFontSize))
                        .foregroundColor(themeColor: .textSecondary)
                        .padding(.top, Values.largeSpacing)

                    DakinLTRText(text: "\(offer.email)@\(offer.domain)", size: Values.mediumFontSize, isBold: true)
                        .padding(.top, Values.verySmallSpacing)
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard offer == nil else { return }

        /// Only Latin letters of the name go to the server, as a hint for the email
        let hint: String = String(DakinSignup.current.displayName.lowercased().filter { $0.isASCII && $0.isLetter }.prefix(12))

        do {
            let result: DakinAPI.Offer = try await DakinAPI.offer(hint: hint, using: dependencies)
            await MainActor.run {
                offer = result
                selected = result.numbers.first
            }
            await MainActor.run { dakinAutoStep { next() } }
        }
        catch {
            await MainActor.run { self.error = dakinMessage(for: error) }
        }
    }

    private func next() {
        guard let offer: DakinAPI.Offer = offer, let selected: String = selected else { return }

        let signup: DakinSignup = DakinSignup.current
        signup.number = selected
        signup.email = offer.email
        signup.domain = offer.domain
        signup.price = offer.price
        dakinPush(DakinPaymentScreen(dependencies: dependencies), from: host)
    }
}

// MARK: - 6. Special number and email

struct DakinSpecialScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var number: String = ""
    @State private var email: String = ""
    @State private var numberError: String? = nil
    @State private var emailError: String? = nil
    @State private var numberOK: Bool = false
    @State private var emailOK: Bool = false
    @State private var domain: String = ""
    @State private var isBusy: Bool = false

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    private var isChecked: Bool { numberOK && emailOK }

    var body: some View {
        DakinStep(
            title: "dakinSpecialNumberTitle".localized(),
            explanation: "",
            buttonTitle: (isChecked ? "next".localized() : "dakinCodeVerify".localized()),
            isBusy: isBusy,
            action: { isChecked ? next() : check() }
        ) {
            VStack(alignment: .leading, spacing: Values.smallSpacing) {
                SessionTextField(
                    $number,
                    placeholder: "dakinNumberSpecialPlaceholder".localized(),
                    error: $numberError,
                    type: .thin,
                    accessibility: Accessibility(identifier: "Special number", label: "Special number")
                )
                .keyboardType(.numberPad)
                .onChange(of: number) { _ in numberOK = false }

                if numberOK {
                    Text("dakinNumberAvailable".localized())
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                }

                Text("dakinSpecialEmailTitle".localized())
                    .bold()
                    .font(.system(size: Values.veryLargeFontSize))
                    .foregroundColor(themeColor: .textPrimary)
                    .padding(.top, Values.largeSpacing)

                SessionTextField(
                    $email,
                    placeholder: "dakinEmailPlaceholder".localized(),
                    error: $emailError,
                    type: .thin,
                    accessibility: Accessibility(identifier: "Special email", label: "Special email")
                )
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
                .onChange(of: email) { _ in emailOK = false }

                Text("dakinEmailHint".localized())
                    .font(.system(size: Values.verySmallFontSize))
                    .foregroundColor(themeColor: .textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if emailOK {
                    DakinLTRText(text: "\(cleanEmail)@\(domain)", size: Values.smallFontSize, isBold: true)
                    Text("dakinEmailAvailable".localized())
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                }
            }
        }
        .onAppear {
            /// Debug-only: a number and email nobody has, checked, then on to payment
            dakinAutoStep {
                let stamp: Int = Int(Date().timeIntervalSince1970)
                number = "\(700000 + stamp % 200000)"
                email = String(String(stamp, radix: 26).compactMap { character -> Character? in
                    guard let value: Int = Int(String(character), radix: 26) else { return nil }

                    return Character(UnicodeScalar(UInt8(97 + value)))
                })
                check()
                dakinAutoStep { next() }
            }
        }
    }

    private var cleanNumber: String { dakinDigits(number) }
    private var cleanEmail: String { email.trimmingCharacters(in: .whitespaces).lowercased() }

    private func check() {
        numberError = (DakinAPI.isNumber(cleanNumber) ? nil : "dakinNumberInvalid".localized())
        emailError = (cleanEmail.range(of: "^[a-z]{3,20}$", options: .regularExpression) != nil ?  // stringlint:ignore
            nil :
            "dakinEmailInvalid".localized()
        )
        guard numberError == nil && emailError == nil else { return }

        isBusy = true
        let number: String = cleanNumber
        let email: String = cleanEmail
        Task {
            let numberResult: Result<Bool, Error> = await Result(catching: {
                try await DakinAPI.checkNumber(number, using: dependencies)
            })
            let emailResult: Result<(Bool, String), Error> = await Result(catching: {
                try await DakinAPI.checkEmailWithDomain(email, using: dependencies)
            })

            await MainActor.run {
                isBusy = false

                switch numberResult {
                    case .success(true): numberOK = true
                    case .success(false): numberError = "dakinNumberTaken".localized()
                    case .failure(let error): numberError = dakinMessage(for: error)
                }

                switch emailResult {
                    case .success(let value) where value.0:
                        emailOK = true
                        domain = value.1
                    case .success: emailError = "dakinEmailTaken".localized()
                    case .failure(let error): emailError = dakinMessage(for: error)
                }
            }
        }
    }

    private func next() {
        let signup: DakinSignup = DakinSignup.current
        signup.number = cleanNumber
        signup.email = cleanEmail
        signup.domain = domain
        signup.price = nil
        dakinPush(DakinPaymentScreen(dependencies: dependencies), from: host)
    }
}

// MARK: - 7. Payment

struct DakinPaymentScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var error: String? = nil
    @State private var isBusy: Bool = false

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    private var signup: DakinSignup { DakinSignup.current }

    var body: some View {
        DakinStep(
            title: "dakinPaymentTitle".localized(),
            explanation: "",
            buttonTitle: "dakinPay".localized(),
            isBusy: isBusy,
            error: error,
            action: pay
        ) {
            VStack(alignment: .leading, spacing: Values.mediumSpacing) {
                VStack(spacing: 0) {
                    row("dakinPaymentPlan".localized(), value: (signup.plan == .random ?
                        "dakinPlanRandom".localized() :
                        "dakinPlanSpecial".localized()
                    ))
                    Line(color: .borderSeparator)
                    row("dakinNumberYours".localized(), ltr: signup.number)
                    Line(color: .borderSeparator)
                    row("dakinEmailYours".localized(), ltr: signup.fullEmail)
                    Line(color: .borderSeparator)
                    row("dakinPaymentAmount".localized(), value: amount)
                    Line(color: .borderSeparator)
                    row("dakinPaymentKind".localized(), value: "dakinPaymentOnce".localized())
                }
                .padding(.horizontal, Values.mediumSpacing)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(themeColor: .borderSeparator)
                )

                Text("dakinPaymentSafe".localized())
                    .font(.system(size: Values.verySmallFontSize))
                    .foregroundColor(themeColor: .textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { dakinAutoStep { pay() } }
    }

    private var amount: String {
        guard let price: Int = signup.price else { return "dakinPriceLater".localized() }

        return "dakinPrice".put(key: "amount", value: price / 100).localized()
    }

    private func row(_ title: String, value: String? = nil, ltr: String? = nil) -> some View {
        HStack(spacing: Values.mediumSpacing) {
            Text(title)
                .font(.system(size: Values.smallFontSize))
                .foregroundColor(themeColor: .textSecondary)

            Spacer(minLength: 0)

            if let ltr: String = ltr {
                DakinLTRText(text: ltr, size: Values.smallFontSize, isBold: true)
            }
            else {
                Text(value ?? "")
                    .bold()
                    .font(.system(size: Values.smallFontSize))
                    .foregroundColor(themeColor: .textPrimary)
            }
        }
        .padding(.vertical, Values.mediumSpacing)
    }

    /// Debug-only: the screenshot run reads the number back to test signing in on a fresh install
    private static func saveForAutoPilot(_ number: String?) {
        guard dakinAutoPilot, let number: String = number else { return }

        let folder: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? number.write(to: folder.appendingPathComponent("dakin-autopilot-number.txt"), atomically: true, encoding: .utf8)  // stringlint:ignore
    }

    /// Part one: a test payment the server records with its own price. Apple in-app purchase, with the
    /// receipt checked on the server, replaces it once the Apple Developer account is open.
    private func pay() {
        isBusy = true
        error = nil
        Task {
            do {
                let owned: DakinAPI.Owned = try await DakinAPI.purchase(
                    plan: signup.plan.rawValue,
                    number: signup.number,
                    email: signup.email,
                    using: dependencies
                )
                DakinNumberStore.set(owned: owned, using: dependencies)
                Self.saveForAutoPilot(owned.number)
                await MainActor.run {
                    isBusy = false
                    dakinPush(DakinPinScreen(dependencies: dependencies), from: host)
                }
            }
            catch {
                await MainActor.run {
                    isBusy = false
                    self.error = dakinMessage(for: error)
                }
            }
        }
    }
}

// MARK: - 8. Sign-in code

struct DakinPinScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var pin: String = ""
    @State private var confirm: String = ""
    @State private var useFaceID: Bool = false
    @State private var error: String? = nil
    @State private var isBusy: Bool = false

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var body: some View {
        DakinStep(
            title: "dakinPinTitle".localized(),
            explanation: "dakinPinDescription".localized(),
            buttonTitle: "next".localized(),
            isBusy: isBusy,
            error: error,
            action: save
        ) {
            VStack(alignment: .leading, spacing: Values.mediumSpacing) {
                DakinSecureField(text: $pin, placeholder: "dakinPinPlaceholder".localized(), isError: error != nil)
                DakinSecureField(text: $confirm, placeholder: "dakinPinConfirm".localized(), isError: error != nil)

                Toggle(isOn: $useFaceID) {
                    Text("dakinPinFaceID".localized())
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                }
                .toggleStyle(SwitchToggleStyle(tint: Color(Theme.PrimaryColor.green.color)))
                .padding(.top, Values.smallSpacing)
            }
        }
        .onAppear {
            dakinAutoStep {
                pin = "246810"  // stringlint:ignore
                confirm = "246810"  // stringlint:ignore
                save()
            }
        }
    }

    private func save() {
        let pin: String = dakinDigits(self.pin)
        guard pin.count == 6 else {
            error = "dakinPinInvalid".localized()
            return
        }
        guard pin == dakinDigits(confirm) else {
            error = "dakinPinMismatch".localized()
            return
        }

        let signup: DakinSignup = DakinSignup.current
        let number: String = (signup.recoverNumber ?? signup.number)
        signup.useFaceID = useFaceID
        error = nil
        isBusy = true

        Task {
            do {
                let seed: Data = await dependencies[singleton: .onboarding].seed
                /// Stretching the code takes a moment, so it runs off the main thread
                let sealed: DakinAPI.SealedPin? = await Task.detached(priority: .userInitiated) {
                    DakinAPI.SealedPin(pin: pin, number: number, seed: seed)
                }.value
                guard let sealed: DakinAPI.SealedPin = sealed else { throw DakinAPI.Failure(code: "failed") }

                if signup.recoverNumber != nil {
                    let owned: DakinAPI.Owned = try await DakinAPI.completeRecovery(
                        number: number,
                        sealed: sealed,
                        using: dependencies
                    )
                    DakinNumberStore.set(owned: owned, using: dependencies)
                }
                else {
                    try await DakinAPI.setPin(sealed, using: dependencies)
                }

                await MainActor.run {
                    isBusy = false

                    /// A forgotten code makes a new key, which needs its name again
                    if signup.recoverNumber != nil {
                        dakinPush(DisplayNameScreen(flow: .register, using: dependencies), from: host)
                    }
                    else {
                        dakinPush(DakinDoneScreen(dependencies: dependencies), from: host)
                    }
                }
            }
            catch {
                await MainActor.run {
                    isBusy = false
                    self.error = dakinMessage(for: error)
                }
            }
        }
    }
}

// MARK: - 9. Done

struct DakinDoneScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var error: String? = nil

    let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var body: some View {
        ZStack(alignment: .center) {
            ThemeColor(.backgroundPrimary).ignoresSafeArea()

            VStack(spacing: Values.largeSpacing) {
                ZStack {
                    Circle()
                        .fill(themeColor: .primary)
                        .frame(width: 72, height: 72)

                    Image(systemName: "checkmark")  // stringlint:ignore
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(.black)
                }

                Text("dakinDoneTitle".localized())
                    .bold()
                    .font(.system(size: Values.veryLargeFontSize))
                    .foregroundColor(themeColor: .textPrimary)

                if let error: String = error {
                    Text(error)
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .danger)
                }
            }
            .padding(.horizontal, Values.veryLargeSpacing)
        }
        .onAppear { host.controller?.navigationItem.hidesBackButton = true }
        .task { await finish() }
    }

    /// Stores the new account, then opens the app. Notifications are asked for there, not during sign-up.
    private func finish() async {
        try? await Task.sleep(for: .seconds(2))

        await dependencies[singleton: .onboarding].setUseAPNS(!dakinAutoPilot)
        let shouldSyncPushTokens: Bool = await dependencies[singleton: .onboarding].useAPNS

        do { try await dependencies[singleton: .onboarding].completeRegistration() }
        catch {
            return await MainActor.run { [dependencies] in
                self.error = "dakinNumberError".localized()
                Onboarding.showRegistrationRefusedAlert(for: error, using: dependencies)
            }
        }

        if DakinSignup.current.useFaceID {
            dependencies.setAsync(.isScreenLockEnabled, true)
        }

        if shouldSyncPushTokens {
            Task.detached(priority: .userInitiated) { [dependencies] in
                try? await SyncPushTokensJob.run(uploadOnlyIfStale: false, using: dependencies)
            }
        }

        DakinSignup.current = DakinSignup()
        await MainActor.run {
            let homeVC: HomeVC = HomeVC(using: dependencies)
            dependencies[singleton: .app].setHomeViewController(homeVC)
            self.host.controller?.navigationController?.setViewControllers([ homeVC ], animated: true)
        }
    }
}

// MARK: - I have an account

struct DakinLoginScreen: View {
    @EnvironmentObject var host: HostWrapper
    @State private var number: String = ""
    @State private var pin: String = ""
    @State private var numberError: String? = nil
    @State private var error: String? = nil
    @State private var isBusy: Bool = false

    let dependencies: Dependencies
    /// Starts a fresh onboarding flow (Landing's), so completing it opens the app as usual
    let setupFor: (Onboarding.Flow) async -> Void

    init(dependencies: Dependencies, setupFor: @escaping (Onboarding.Flow) async -> Void) {
        self.dependencies = dependencies
        self.setupFor = setupFor
    }

    var body: some View {
        DakinStep(
            title: "dakinLoginTitle".localized(),
            explanation: "",
            buttonTitle: "dakinLogin".localized(),
            isBusy: isBusy,
            error: error,
            action: login
        ) {
            VStack(alignment: .leading, spacing: Values.mediumSpacing) {
                SessionTextField(
                    $number,
                    placeholder: "dakinLoginNumber".localized(),
                    error: $numberError,
                    type: .thin,
                    accessibility: Accessibility(identifier: "Number", label: "Number")
                )
                .keyboardType(.numberPad)

                DakinSecureField(text: $pin, placeholder: "dakinPinTitle".localized(), isError: error != nil)

                Button(action: forgot) {
                    Text("dakinLoginForgot".localized())
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(isBusy)
            }
        }
        .onAppear {
            guard let autoNumber: String = dakinAutoLogin else { return }

            dakinAutoStep {
                number = autoNumber
                pin = "246810"  // stringlint:ignore
                login()
            }
        }
    }

    private var cleanNumber: String { dakinDigits(number) }

    private func login() {
        guard DakinAPI.isNumber(cleanNumber) else {
            numberError = "dakinNumberInvalid".localized()
            return
        }
        guard dakinDigits(pin).count == 6 else {
            error = "dakinPinInvalid".localized()
            return
        }

        let number: String = cleanNumber
        let pin: String = dakinDigits(self.pin)
        error = nil
        isBusy = true

        Task {
            do {
                await setupFor(.restore)
                let result: (seed: Data, login: DakinAPI.Login) = try await DakinAPI.login(
                    number: number,
                    pin: pin,
                    using: dependencies
                )
                try await dependencies[singleton: .onboarding].setSeedData(result.seed)

                /// Same check as Session's restore: never write over another account's data on this phone
                let containsOtherAccount: Bool = (
                    (try? await dependencies[singleton: .onboarding].databaseContainsOtherAccountData()) == true
                )
                guard !containsOtherAccount else {
                    return await MainActor.run {
                        isBusy = false
                        Onboarding.showOtherAccountDataAlert(onDismiss: nil, using: dependencies)
                    }
                }

                DakinNumberStore.set(
                    number: result.login.number,
                    email: result.login.email.map { "\($0)@\(result.login.domain ?? "")" },
                    using: dependencies
                )
                /// The system's notification prompt would cover the screenshot run
                await dependencies[singleton: .onboarding].setUseAPNS(!dakinAutoPilot)

                await MainActor.run {
                    isBusy = false
                    dakinPush(LoadingScreen(initialFlow: .restore, using: dependencies), from: host)
                }
            }
            catch {
                await MainActor.run {
                    isBusy = false
                    self.error = dakinMessage(for: error)
                }
            }
        }
    }

    /// Sends a code to the phone registered with this number; a new key then takes the number over
    private func forgot() {
        guard DakinAPI.isNumber(cleanNumber) else {
            numberError = "dakinNumberInvalid".localized()
            return
        }

        let number: String = cleanNumber
        isBusy = true
        Task {
            do {
                await setupFor(.register)
                try await DakinAPI.sendRecoveryCode(number: number, using: dependencies)
                let signup: DakinSignup = DakinSignup()
                signup.recoverNumber = number
                DakinSignup.current = signup

                await MainActor.run {
                    isBusy = false
                    dakinPush(DakinCodeScreen(dependencies: dependencies), from: host)
                }
            }
            catch {
                await MainActor.run {
                    isBusy = false
                    self.error = dakinMessage(for: error)
                }
            }
        }
    }
}

// MARK: - Guest

struct DakinGuestScreen: View {
    @EnvironmentObject var host: HostWrapper

    let onRegister: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            ThemeColor(.backgroundPrimary).ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: Values.mediumSpacing) {
                    Text("dakinGuestBanner".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_primaryFilledText)

                    Spacer(minLength: 0)

                    Button {
                        host.controller?.navigationController?.popToRootViewController(animated: false)
                        onRegister()
                    } label: {
                        Text("dakinGuestRegister".localized())
                            .bold()
                            .font(.system(size: Values.smallFontSize))
                            .foregroundColor(themeColor: .sessionButton_primaryFilledText)
                            .padding(.horizontal, Values.mediumSpacing)
                            .padding(.vertical, Values.smallSpacing)
                            .overlay(
                                Capsule()
                                    .stroke(themeColor: .sessionButton_primaryFilledText)
                            )
                    }
                }
                .padding(.horizontal, Values.largeSpacing)
                .padding(.vertical, Values.smallSpacing)
                .backgroundColor(themeColor: .sessionButton_primaryFilledBackground)

                Spacer(minLength: 0)

                Text("dakinGuestBody".localized())
                    .font(.system(size: Values.smallFontSize))
                    .foregroundColor(themeColor: .textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Values.massiveSpacing)

                Spacer(minLength: 0)
            }
        }
    }
}
