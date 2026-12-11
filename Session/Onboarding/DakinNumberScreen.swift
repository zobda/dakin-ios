// Copyright © 2026 Dakin. GPLv3, based on Session by the Session Technology Foundation.
//
// Picking the account's six-digit number: random (one set of six, no refresh) or special
// (any free number the member types). Built from the same pieces as Session's onboarding.

import SwiftUI
import SessionUIKit
import SessionMessagingKit
import SignalUtilitiesKit
import SessionUtilitiesKit

/// The account's number, kept per account so a second account later gets its own
enum DakinNumberStore {
    private static func key(using dependencies: Dependencies) -> String {
        "dakinNumber-\(dependencies[cache: .general].sessionId.hexString)"  // stringlint:ignore
    }

    static func number(using dependencies: Dependencies) -> String? {
        UserDefaults.standard.string(forKey: key(using: dependencies))
    }

    static func set(_ number: String, using dependencies: Dependencies) {
        UserDefaults.standard.set(number, forKey: key(using: dependencies))
    }

    /// What the member shares and shows: the number once they have one, otherwise the Session ID
    static func shareableId(using dependencies: Dependencies) -> String {
        number(using: dependencies) ?? dependencies[cache: .general].sessionId.hexString
    }

    /// Asks the server once if this account already has a number (e.g. after restoring it)
    static func refresh(using dependencies: Dependencies) async -> String? {
        if let number: String = number(using: dependencies) { return number }
        guard
            DakinAPI.baseURL != nil,
            let number: String = try? await DakinAPI.me(using: dependencies).number
        else { return nil }

        set(number, using: dependencies)
        return number
    }
}

struct DakinNumberScreen: View {
    @EnvironmentObject var host: HostWrapper

    @State private var special: Bool = false
    @State private var offered: [String] = []
    @State private var selected: String? = nil
    @State private var specialNumber: String = ""
    @State private var specialAvailable: Bool? = nil
    @State private var error: String? = nil
    @State private var isBusy: Bool = false

    private let dependencies: Dependencies
    private let onDone: () -> Void

    init(using dependencies: Dependencies, onDone: @escaping () -> Void) {
        self.dependencies = dependencies
        self.onDone = onDone
    }

    private var chosen: String? {
        special ? (specialAvailable == true ? specialNumber : nil) : selected
    }

    var body: some View {
        ZStack(alignment: .center) {
            ThemeColor(.backgroundPrimary).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Values.mediumSpacing) {
                    Text("dakinNumberTitle".localized())
                        .bold()
                        .font(.system(size: Values.veryLargeFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                        .padding(.top, Values.massiveSpacing)

                    Text("dakinNumberDescription".localized())
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: Values.smallSpacing) {
                        kindButton("dakinNumberRandom".localized(), isOn: !special) { special = false }
                        kindButton("dakinNumberSpecial".localized(), isOn: special) { special = true }
                    }

                    if special {
                        specialSection
                    }
                    else {
                        randomSection
                    }

                    if let error: String = error {
                        Text(error)
                            .font(.system(size: Values.smallFontSize))
                            .foregroundColor(themeColor: .danger)
                    }
                }
                .padding(.horizontal, Values.veryLargeSpacing)
                .padding(.bottom, Values.largeButtonHeight + Values.massiveSpacing)
            }

            VStack {
                Spacer(minLength: 0)

                Button {
                    claim()
                } label: {
                    Text("theContinue".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_primaryFilledText)
                        .frame(maxWidth: .infinity, maxHeight: Values.largeButtonHeight, alignment: .center)
                        .background(Capsule().fill(themeColor: .sessionButton_primaryFilledBackground))
                }
                .disabled(chosen == nil || isBusy)
                .opacity(chosen == nil || isBusy ? 0.5 : 1)
                .accessibility(Accessibility(identifier: "Continue", label: "Continue"))
                .padding(.horizontal, Values.massiveSpacing)
            }
            .padding(.vertical, Values.mediumSpacing)

            if isBusy {
                ProgressView()
            }
        }
        .task { await loadOffer() }
    }

    // MARK: - Sections

    private var randomSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("dakinNumberRandomDescription".localized())
                .font(.system(size: Values.verySmallFontSize))
                .foregroundColor(themeColor: .textSecondary)
                .padding(.bottom, Values.smallSpacing)

            ForEach(offered, id: \.self) { number in
                Button {
                    selected = number
                } label: {
                    HStack {
                        Text(number)
                            .font(.system(size: Values.largeFontSize, weight: .semibold).monospacedDigit())
                            .foregroundColor(themeColor: .textPrimary)
                            .environment(\.layoutDirection, .leftToRight)

                        Spacer()

                        Image(systemName: (selected == number ? "largecircle.fill.circle" : "circle"))
                            .foregroundColor(themeColor: (selected == number ? .sessionButton_text : .textSecondary))
                    }
                    .padding(.vertical, Values.smallSpacing)
                }

                Line(color: .borderSeparator)
            }
        }
    }

    private var specialSection: some View {
        VStack(alignment: .leading, spacing: Values.smallSpacing) {
            SessionTextField(
                $specialNumber,
                placeholder: "dakinNumberSpecialPlaceholder".localized(),
                error: $error,
                accessibility: Accessibility(identifier: "Special number", label: "Special number")
            )
            .keyboardType(.numberPad)
            .onChange(of: specialNumber) { _, value in
                specialAvailable = nil
                error = nil
                guard DakinAPI.isNumber(value) else { return }
                Task { await checkSpecial(value) }
            }

            if let available: Bool = specialAvailable {
                Text((available ? "dakinNumberAvailable" : "dakinNumberTaken").localized())
                    .font(.system(size: Values.smallFontSize))
                    .foregroundColor(themeColor: (available ? .textPrimary : .danger))
            }
        }
    }

    private func kindButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .bold()
                .font(.system(size: Values.smallFontSize))
                .foregroundColor(themeColor: (isOn ? .sessionButton_primaryFilledText : .sessionButton_text))
                .frame(maxWidth: .infinity, minHeight: Values.mediumButtonHeight)
                .background(Capsule().fill(themeColor: (isOn ? .sessionButton_primaryFilledBackground : .clear)))
                .overlay(Capsule().stroke(themeColor: .sessionButton_border))
        }
    }

    // MARK: - Server

    private func loadOffer() async {
        guard offered.isEmpty else { return }

        do {
            let offer: DakinAPI.Offer = try await DakinAPI.offer(using: dependencies)
            await MainActor.run {
                offered = offer.numbers
                selected = offer.numbers.first
            }

            /// The screenshot run takes the first number on its own
            if dakinAutoPilot { await MainActor.run { claim() } }
        }
        catch let failure as DakinAPI.Failure where failure.code == "has_number" {
            _ = await DakinNumberStore.refresh(using: dependencies)
            await MainActor.run { onDone() }
        }
        catch {
            await MainActor.run { self.error = "dakinNumberError".localized() }
        }
    }

    private func checkSpecial(_ number: String) async {
        let available: Bool? = try? await DakinAPI.check(number, using: dependencies).available
        await MainActor.run {
            guard specialNumber == number else { return }

            if let available: Bool = available { specialAvailable = available }
            else { error = "dakinNumberError".localized() }
        }
    }

    private func claim() {
        guard let number: String = chosen, !isBusy else { return }

        isBusy = true
        error = nil
        Task {
            do {
                let claimed: DakinAPI.Claimed = try await DakinAPI.claim(number, special: special, using: dependencies)
                DakinNumberStore.set(claimed.number, using: dependencies)
                await MainActor.run { isBusy = false; onDone() }
            }
            catch let failure as DakinAPI.Failure where failure.code == "unavailable" {
                await MainActor.run { isBusy = false; error = "dakinNumberTaken".localized() }
            }
            catch {
                await MainActor.run { isBusy = false; self.error = "dakinNumberError".localized() }
            }
        }
    }
}
