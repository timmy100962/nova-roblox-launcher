import Foundation

struct NovaPreset: Identifiable {
    let id: String
    let name: String
    let detail: String
    let file: String
    let icon: String
}

enum BuiltInAssets {
    static let fonts = [
        NovaPreset(id: "pixel", name: "Pixel Blocks", detail: "Square Latin small caps", file: "Fonts/NovaPixelBlocks.ttf", icon: "textformat"),
        NovaPreset(id: "soft", name: "Soft Arcade", detail: "Rounded Latin small caps", file: "Fonts/NovaSoftArcade.ttf", icon: "textformat"),
        NovaPreset(id: "terminal", name: "Terminal", detail: "Narrow pixel lettering", file: "Fonts/NovaTerminal.ttf", icon: "textformat"),
        NovaPreset(id: "dotmatrix", name: "Dot Matrix", detail: "Original Nova display font", file: "Fonts/NovaDotMatrix.ttf", icon: "textformat"),
        NovaPreset(id: "microdots", name: "Micro Dots", detail: "Original Nova display font", file: "Fonts/NovaMicroDots.ttf", icon: "textformat"),
        NovaPreset(id: "ringdot", name: "Ring Dot", detail: "Original Nova display font", file: "Fonts/NovaRingDot.ttf", icon: "textformat"),
        NovaPreset(id: "diamondpixel", name: "Diamond Pixel", detail: "Original Nova display font", file: "Fonts/NovaDiamondPixel.ttf", icon: "textformat"),
        NovaPreset(id: "hexpixel", name: "Hex Pixel", detail: "Original Nova display font", file: "Fonts/NovaHexPixel.ttf", icon: "textformat"),
        NovaPreset(id: "softtile", name: "Soft Tile", detail: "Original Nova display font", file: "Fonts/NovaSoftTile.ttf", icon: "textformat"),
        NovaPreset(id: "scanline", name: "Scanline", detail: "Original Nova display font", file: "Fonts/NovaScanline.ttf", icon: "textformat"),
        NovaPreset(id: "stencilcut", name: "Stencil Cut", detail: "Original Nova display font", file: "Fonts/NovaStencilCut.ttf", icon: "textformat"),
        NovaPreset(id: "circuittrace", name: "Circuit Trace", detail: "Original Nova display font", file: "Fonts/NovaCircuitTrace.ttf", icon: "textformat"),
        NovaPreset(id: "crosspixel", name: "Cross Pixel", detail: "Original Nova display font", file: "Fonts/NovaCrossPixel.ttf", icon: "textformat"),
        NovaPreset(id: "outlinetile", name: "Outline Tile", detail: "Original Nova display font", file: "Fonts/NovaOutlineTile.ttf", icon: "textformat"),
        NovaPreset(id: "doubletile", name: "Double Tile", detail: "Original Nova display font", file: "Fonts/NovaDoubleTile.ttf", icon: "textformat"),
        NovaPreset(id: "slantblock", name: "Slant Block", detail: "Original Nova display font", file: "Fonts/NovaSlantBlock.ttf", icon: "textformat"),
        NovaPreset(id: "wideblock", name: "Wide Block", detail: "Original Nova display font", file: "Fonts/NovaWideBlock.ttf", icon: "textformat"),
        NovaPreset(id: "narrowblock", name: "Narrow Block", detail: "Original Nova display font", file: "Fonts/NovaNarrowBlock.ttf", icon: "textformat"),
        NovaPreset(id: "barcode", name: "Bar Code", detail: "Original Nova display font", file: "Fonts/NovaBarCode.ttf", icon: "textformat"),
        NovaPreset(id: "brickpixel", name: "Brick Pixel", detail: "Original Nova display font", file: "Fonts/NovaBrickPixel.ttf", icon: "textformat"),
        NovaPreset(id: "starpixel", name: "Star Pixel", detail: "Original Nova display font", file: "Fonts/NovaStarPixel.ttf", icon: "textformat"),
        NovaPreset(id: "neonslash", name: "Neon Slash", detail: "Original Nova display font", file: "Fonts/NovaNeonSlash.ttf", icon: "textformat"),
        NovaPreset(id: "cornerpixel", name: "Corner Pixel", detail: "Original Nova display font", file: "Fonts/NovaCornerPixel.ttf", icon: "textformat"),
        NovaPreset(id: "triangletile", name: "Triangle Tile", detail: "Original Nova display font", file: "Fonts/NovaTriangleTile.ttf", icon: "textformat"),
        NovaPreset(id: "octagonpixel", name: "Octagon Pixel", detail: "Original Nova display font", file: "Fonts/NovaOctagonPixel.ttf", icon: "textformat"),
        NovaPreset(id: "splithorizontal", name: "Split Horizontal", detail: "Original Nova display font", file: "Fonts/NovaSplitHorizontal.ttf", icon: "textformat"),
        NovaPreset(id: "splitvertical", name: "Split Vertical", detail: "Original Nova display font", file: "Fonts/NovaSplitVertical.ttf", icon: "textformat"),
        NovaPreset(id: "checkertile", name: "Checker Tile", detail: "Original Nova display font", file: "Fonts/NovaCheckerTile.ttf", icon: "textformat"),
        NovaPreset(id: "finegrid", name: "Fine Grid", detail: "Original Nova display font", file: "Fonts/NovaFineGrid.ttf", icon: "textformat"),
        NovaPreset(id: "wirematrix", name: "Wire Matrix", detail: "Original Nova display font", file: "Fonts/NovaWireMatrix.ttf", icon: "textformat"),
        NovaPreset(id: "signaldot", name: "Signal Dot", detail: "Original Nova display font", file: "Fonts/NovaSignalDot.ttf", icon: "textformat"),
        NovaPreset(id: "doubleslash", name: "Double Slash", detail: "Original Nova display font", file: "Fonts/NovaDoubleSlash.ttf", icon: "textformat"),
        NovaPreset(id: "arrowpixel", name: "Arrow Pixel", detail: "Original Nova display font", file: "Fonts/NovaArrowPixel.ttf", icon: "textformat"),
        NovaPreset(id: "wavetile", name: "Wave Tile", detail: "Original Nova display font", file: "Fonts/NovaWaveTile.ttf", icon: "textformat"),
        NovaPreset(id: "diamondring", name: "Diamond Ring", detail: "Original Nova display font", file: "Fonts/NovaDiamondRing.ttf", icon: "textformat"),
        NovaPreset(id: "halftone", name: "Half Tone", detail: "Original Nova display font", file: "Fonts/NovaHalfTone.ttf", icon: "textformat"),
        NovaPreset(id: "squarering", name: "Square Ring", detail: "Original Nova display font", file: "Fonts/NovaSquareRing.ttf", icon: "textformat"),
        NovaPreset(id: "steppixel", name: "Step Pixel", detail: "Original Nova display font", file: "Fonts/NovaStepPixel.ttf", icon: "textformat"),
        NovaPreset(id: "linematrix", name: "Line Matrix", detail: "Original Nova display font", file: "Fonts/NovaLineMatrix.ttf", icon: "textformat")
    ]
    static let cursors = [
        NovaPreset(id: "violetArrow", name: "Violet Arrow", detail: "Purple pointer", file: "Cursors/VioletArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "mintArrow", name: "Mint Arrow", detail: "Mint pointer", file: "Cursors/MintArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "amberArrow", name: "Amber Arrow", detail: "Gold pointer", file: "Cursors/AmberArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "violetPixel", name: "Violet Pixel", detail: "Pixel pointer", file: "Cursors/VioletPixel.png", icon: "scope"),
        NovaPreset(id: "mintPixel", name: "Mint Pixel", detail: "Pixel pointer", file: "Cursors/MintPixel.png", icon: "scope"),
        NovaPreset(id: "amberPixel", name: "Amber Pixel", detail: "Pixel pointer", file: "Cursors/AmberPixel.png", icon: "scope"),
        NovaPreset(id: "whiteArrow", name: "White Arrow", detail: "Clean white pointer", file: "Cursors/WhiteArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "blackArrow", name: "Black Arrow", detail: "Dark pointer, white edge", file: "Cursors/BlackArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "redArrow", name: "Red Arrow", detail: "Red pointer", file: "Cursors/RedArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "blueArrow", name: "Blue Arrow", detail: "Blue pointer", file: "Cursors/BlueArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "pinkArrow", name: "Pink Arrow", detail: "Pink pointer", file: "Cursors/PinkArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "rainbowArrow", name: "Rainbow Arrow", detail: "All the colors", file: "Cursors/RainbowArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "galaxyArrow", name: "Galaxy Arrow", detail: "Purple with little stars", file: "Cursors/GalaxyArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "neonArrow", name: "Neon Arrow", detail: "Sharp cyan pointer", file: "Cursors/NeonArrow.png", icon: "cursorarrow"),
        NovaPreset(id: "hand", name: "Hand", detail: "Pointing finger", file: "Cursors/Hand.png", icon: "cursorarrow"),
        NovaPreset(id: "sword", name: "Sword", detail: "The tip does the pointing", file: "Cursors/Sword.png", icon: "cursorarrow"),
        NovaPreset(id: "dot", name: "Dot", detail: "Small white dot", file: "Cursors/Dot.png", icon: "cursorarrow"),
        NovaPreset(id: "ring", name: "Ring", detail: "Circle with a dot", file: "Cursors/Ring.png", icon: "cursorarrow"),
        NovaPreset(id: "star", name: "Star", detail: "Gold star", file: "Cursors/Star.png", icon: "cursorarrow"),
        NovaPreset(id: "heart", name: "Heart", detail: "Pink heart", file: "Cursors/Heart.png", icon: "cursorarrow")
    ]
    static let sounds = [
        NovaPreset(id: "brick", name: "Brick Clatter", detail: "Original plastic brick impacts · death target", file: "Sounds/BrickClatter.ogg", icon: "square.stack.3d.up"),
        NovaPreset(id: "pop", name: "Soft Pop", detail: "Short rounded pop", file: "Sounds/SoftPop.ogg", icon: "speaker.wave.2"),
        NovaPreset(id: "blip", name: "Digital Blip", detail: "Bright electronic blip", file: "Sounds/DigitalBlip.ogg", icon: "speaker.wave.2"),
        NovaPreset(id: "hit", name: "Retro Hit", detail: "Low electronic impact", file: "Sounds/RetroHit.ogg", icon: "speaker.wave.2")
    ]
    static let textures = [
        NovaPreset(id: "Violet", name: "Violet Grid", detail: "Purple loading art and grids", file: "Textures/Violet/LoadingBKG.png", icon: "square.grid.3x3"),
        NovaPreset(id: "Mint", name: "Mint Circuit", detail: "Mint loading art and grids", file: "Textures/Mint/LoadingBKG.png", icon: "square.grid.3x3"),
        NovaPreset(id: "Amber", name: "Amber Arcade", detail: "Gold loading art and grids", file: "Textures/Amber/LoadingBKG.png", icon: "square.grid.3x3")
    ]
    static func root(_ override: URL? = nil) throws -> URL {
        if let override { return override }
        guard let resources = Bundle.main.resourceURL else { throw RobloxModError.message("Preset resources are missing.") }
        return resources.appendingPathComponent("Presets", isDirectory: true)
    }
    static func data(_ file: String, root override: URL? = nil) throws -> Data {
        try Data(contentsOf: root(override).appendingPathComponent(file))
    }
    static func applyTexture(_ id: String, resources: URL, root: URL? = nil) throws {
        guard textures.contains(where: { $0.id == id }) else { throw RobloxModError.message("Unknown texture preset.") }
        let mapping = [
            ("LoadingBKG.png", "content/textures/ui/LoadingBKG.png"),
            ("GuiImagePlaceholder.png", "content/textures/ui/GuiImagePlaceholder.png"),
            ("Grid128.png", "content/textures/grid2.png"),
            ("Grid256.png", "content/textures/grid4.png"),
            ("Grid512.png", "content/textures/grid16.png")
        ]
        for (file, target) in mapping {
            let bytes = try data("Textures/\(id)/\(file)", root: root)
            try RobloxModBuilder.replaceResource(target, data: bytes, resources: resources)
        }
    }
}
