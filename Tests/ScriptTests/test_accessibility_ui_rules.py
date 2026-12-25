"""Reglas de interfaz: nombres accesibles, contraste de los textos y alternativa de teclado."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "Sources/ZEUVEApp"
FILES = {p: p.read_text(encoding="utf-8") for p in sorted(APP.rglob("*.swift"))}


def luminance(value: int) -> float:
    def linear(channel: int) -> float:
        c = channel / 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    return 0.2126 * linear(value >> 16) + 0.7152 * linear(value >> 8 & 0xFF) + 0.0722 * linear(value & 0xFF)


def contrast(a: int, b: int) -> float:
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


class AccessibilityUIRulesTests(unittest.TestCase):
    def test_controls_have_a_name(self) -> None:
        for path, text in FILES.items():
            self.assertIsNone(re.search(r'\b(Toggle|Picker|TextField|SecureField|Slider)\(""', text), path.name)

    def test_icon_only_buttons_have_an_accessible_name(self) -> None:
        missing = []
        for path, text in FILES.items():
            for match in re.finditer(r"label: \{\s*Image\(systemName:[^\n]*\)[^\n{}]*\s*\}", text):
                if "accessibilityLabel" not in text[match.start():match.end() + 350]:
                    missing.append(f"{path.name}:{text[:match.start()].count(chr(10)) + 1}")
        self.assertEqual(missing, [])

    def test_sliders_and_text_editors_have_an_accessible_name(self) -> None:
        for path, text in FILES.items():
            for match in re.finditer(r"\b(Slider|TextEditor)\(", text):
                self.assertIn("accessibilityLabel", text[match.start():match.start() + 900],
                              f"{path.name}:{text[:match.start()].count(chr(10)) + 1}")

    def test_text_colors_reach_4_5_in_both_themes(self) -> None:
        source = FILES[APP / "Components/ZEUVEColors.swift"]
        colors = re.findall(r"var (zeuve\w+): Color \{ \.zeuve\(light: 0x([\w_]+), dark: 0x([\w_]+)\)", source)
        self.assertEqual(len(colors), 6)
        for name, light, dark in colors:
            light, dark = (int(v.replace("_", ""), 16) for v in (light, dark))
            # Fondos más desfavorables medidos: tarjetas grises en claro y elevadas en oscuro.
            self.assertGreaterEqual(contrast(light, 0xE6E6E6), 4.5, name)
            self.assertGreaterEqual(contrast(dark, 0x3C3C3C), 4.5, name)

    def test_low_contrast_system_colors_are_not_used_for_text(self) -> None:
        for path, text in FILES.items():
            # La lista de participantes es seleccionable: el sistema adapta el texto a la fila activa.
            if path.name == "ChatParticipantsView.swift":
                continue
            found = re.search(r"foregroundStyle\(\.(secondary|tertiary|green|orange|red|blue)\)", text)
            self.assertIsNone(found, path.name)

    def test_modules_can_be_reordered_without_dragging(self) -> None:
        settings = FILES[APP / "SettingsView.swift"]
        for required in ("shiftNavigationModule(targetID, by: offset)", "canShiftNavigationModule(targetID, by: offset)",
                         "Subir \\(name)", "Bajar \\(name)", ".draggable(targetID)"):
            self.assertIn(required, settings)

    def test_internal_codes_are_not_shown(self) -> None:
        joined = "\n".join(FILES.values())
        for forbidden in ("item.status.rawValue", "executionKind.rawValue", "currentItem: value.canonicalID",
                          "Pendiente de prueba técnica", "archivo(s)"):
            self.assertNotIn(forbidden, joined)


if __name__ == "__main__":
    unittest.main()
