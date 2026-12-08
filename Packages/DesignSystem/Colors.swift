import SwiftUI

/// Token colore del DesignSystem (§ 9), con varianti chiare e scure. Sono usati anche per il testo
/// degli importi: la variante chiara è più scura dei colori di sistema, per un contrasto leggibile sul bianco.
/// Ogni colore ha anche le varianti per "Aumenta contrasto" (MIGLIORIE-GRAFICHE G5): più scure in chiaro,
/// più chiare in scuro. Il colore non è mai l'unica informazione: gli importi hanno sempre il segno.
public extension Color {
    static let income = Color(
        light: (0.10, 0.50, 0.22), dark: (0.19, 0.82, 0.35),
        highContrastLight: (0.04, 0.38, 0.14), highContrastDark: (0.42, 0.92, 0.54)
    )
    static let expense = Color(
        light: (0.78, 0.16, 0.16), dark: (1.00, 0.41, 0.38),
        highContrastLight: (0.60, 0.07, 0.07), highContrastDark: (1.00, 0.60, 0.57)
    )
    /// Trasferimenti tra conti: né entrata né uscita (§ 8.8).
    static let transfer = Color(
        light: (0.29, 0.31, 0.78), dark: (0.55, 0.60, 1.00),
        highContrastLight: (0.19, 0.21, 0.62), highContrastDark: (0.72, 0.76, 1.00)
    )
    /// Acquisti e vendite di asset (§ 8.9): distinti da entrate, uscite e trasferimenti.
    static let investment = Color(
        light: (0.62, 0.36, 0.05), dark: (1.00, 0.70, 0.30),
        highContrastLight: (0.47, 0.26, 0.02), highContrastDark: (1.00, 0.81, 0.52)
    )
}

private extension Color {
    typealias RGB = (Double, Double, Double)

    init(light: RGB, dark: RGB, highContrastLight: RGB, highContrastDark: RGB) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            let rgb: RGB = switch match {
            case .darkAqua: dark
            case .accessibilityHighContrastAqua: highContrastLight
            case .accessibilityHighContrastDarkAqua: highContrastDark
            default: light
            }
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
        #else
        self.init(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHighContrast = traits.accessibilityContrast == .high
            let rgb: RGB = switch (isDark, isHighContrast) {
            case (false, false): light
            case (true, false): dark
            case (false, true): highContrastLight
            case (true, true): highContrastDark
            }
            return UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
        #endif
    }
}
