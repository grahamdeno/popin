import SwiftUI
import UIKit

/// Colors the app and the widgets share. Light and Dark values; contrast is checked in HomeLayoutTests.
enum Tokens {
    /// Titles and body.
    static let ink = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF7 / 255, alpha: 1)
            : UIColor(red: 0x14 / 255, green: 0x14 / 255, blue: 0x14 / 255, alpha: 1)
    })
    /// Second lines. 8:1 on the light canvas; at least 4.5:1 on the dark card.
    static let secondary = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0xC8 / 255, green: 0xC8 / 255, blue: 0xCE / 255, alpha: 1)
            : UIColor(red: 0x4A / 255, green: 0x4A / 255, blue: 0x4A / 255, alpha: 1)
    })
    /// The screen ground: warm off-white in Light, deep obsidian in Dark.
    static let canvas = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0x0E / 255, green: 0x0E / 255, blue: 0x11 / 255, alpha: 1)
            : UIColor(red: 0xFA / 255, green: 0xF9 / 255, blue: 0xFA / 255, alpha: 1)
    })
    /// Elevated card surface.
    static let card = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x22 / 255, alpha: 1)
            : UIColor.white
    })
    /// Settings ground, one step from the card.
    static let grouped = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0x12 / 255, green: 0x12 / 255, blue: 0x16 / 255, alpha: 1)
            : UIColor(white: 0.965, alpha: 1)
    })
    static let hairline = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0x2C / 255, green: 0x2C / 255, blue: 0x34 / 255, alpha: 1)
            : UIColor(red: 0xE8 / 255, green: 0xE6 / 255, blue: 0xEA / 255, alpha: 1)
    })
    /// Quiet fill behind secondary pills.
    static let quietFill = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(red: 0x14 / 255, green: 0x14 / 255, blue: 0x14 / 255, alpha: 0.06)
    })

    /// Hex values used by the contrast tests (the live Colors above follow the current appearance).
    enum Hex {
        static let inkLight: UInt32 = 0x141414
        static let inkDark: UInt32 = 0xF5F5F7
        static let secondaryLight: UInt32 = 0x4A4A4A
        static let secondaryDark: UInt32 = 0xC8C8CE
        static let canvasLight: UInt32 = 0xFAF9FA
        static let canvasDark: UInt32 = 0x0E0E11
        static let cardLight: UInt32 = 0xFFFFFF
        static let cardDark: UInt32 = 0x1C1C22
    }
}
