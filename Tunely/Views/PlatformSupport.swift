import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Petits écarts entre iOS et macOS, regroupés ici pour garder les vues communes lisibles.
enum Clipboard {
    @MainActor static var string: String? {
        get {
            #if os(iOS)
            UIPasteboard.general.string
            #else
            NSPasteboard.general.string(forType: .string)
            #endif
        }
        set {
            #if os(iOS)
            UIPasteboard.general.string = newValue
            #else
            NSPasteboard.general.clearContents()
            if let newValue { NSPasteboard.general.setString(newValue, forType: .string) }
            #endif
        }
    }
}

extension View {
    /// Titre compact dans la barre de navigation (iOS uniquement).
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Saisie technique : ni majuscule automatique ni correction (iOS ; macOS ne corrige pas ces champs).
    func plainTextInput() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }

    /// Clavier numérique pour les codes à usage unique (iOS).
    func numericKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }

    /// Taille d'une feuille modale : sur macOS elle ne prend pas l'écran entier.
    func sheetFrame(width: CGFloat = 520, height: CGFloat = 560) -> some View {
        #if os(macOS)
        // Les feuilles n'héritent pas du style de la fenêtre : formulaires groupés et interrupteurs, comme sur iOS.
        formStyle(.grouped)
            .toggleStyle(.switch)
            .frame(minWidth: min(width, 460), idealWidth: width, minHeight: 360, idealHeight: min(height, 500))
        #else
        self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// Barre du bas sur iOS ; emplacement par défaut de la barre d'outils sur macOS.
    static var bottomBarOrAutomatic: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .automatic
        #endif
    }
}
