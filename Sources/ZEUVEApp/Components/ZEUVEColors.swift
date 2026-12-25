import AppKit
import SwiftUI

/// Colores de texto con contraste de al menos 4,5:1 en los temas claro y oscuro.
/// Los del sistema se quedan entre 1,7:1 y 3,1:1 sobre fondo claro.
/// Usar estos en textos e iconos con significado; los del sistema solo para fondos y trazos.
extension ShapeStyle where Self == Color {
    static var zeuveSecondary: Color { .zeuve(light: 0x55_55_55, dark: 0xB8_B8_B8) }
    static var zeuveTertiary: Color { .zeuve(light: 0x63_63_63, dark: 0xAB_AB_AB) }
    static var zeuveGreen: Color { .zeuve(light: 0x1B_6E_35, dark: 0x4C_D9_6B) }
    static var zeuveOrange: Color { .zeuve(light: 0x92_4A_00, dark: 0xFF_A6_3D) }
    static var zeuveRed: Color { .zeuve(light: 0xB3_1F_18, dark: 0xFF_8A_80) }
    static var zeuveBlue: Color { .zeuve(light: 0x0A_55_B5, dark: 0x6C_B4_FF) }
}

private extension Color {
    static func zeuve(light: Int, dark: Int) -> Color {
        func color(_ value: Int) -> NSColor {
            NSColor(
                srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? color(dark) : color(light)
        })
    }
}
