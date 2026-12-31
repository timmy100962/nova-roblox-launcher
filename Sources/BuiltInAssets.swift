import Foundation

struct NovaPreset: Identifiable {
    let id: String
    let name: String
    let detail: String
    let file: String
    let icon: String
    /// The macOS name of a font you added yourself. Its file is in Nova's own folder.
    var added: String? = nil
    /// The macOS name of a font. Nova's own files are called the same.
    var font: String { added ?? ((file as NSString).lastPathComponent as NSString).deletingPathExtension }
}

enum BuiltInAssets {
    static let fonts = [
        // Free fonts by other people, with their licenses next to them.
        NovaPreset(id: "lilitaone", name: "Lilita One", detail: "Thick and friendly", file: "Fonts/Open/LilitaOne.ttf", icon: "textformat"),
        NovaPreset(id: "luckiestguy", name: "Luckiest Guy", detail: "Big cartoon capitals", file: "Fonts/Open/LuckiestGuy-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "titanone", name: "Titan One", detail: "Fat and round", file: "Fonts/Open/TitanOne.ttf", icon: "textformat"),
        NovaPreset(id: "bangers", name: "Bangers", detail: "Comic book shouting", file: "Fonts/Open/Bangers-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "chewy", name: "Chewy", detail: "Soft and bouncy", file: "Fonts/Open/Chewy-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "boogaloo", name: "Boogaloo", detail: "Playful and narrow", file: "Fonts/Open/Boogaloo-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "rubikbubbles", name: "Rubik Bubbles", detail: "Letters made of bubbles", file: "Fonts/Open/RubikBubbles-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "comicneue", name: "Comic Neue", detail: "Like Comic Sans, cleaner", file: "Fonts/Open/ComicNeue-Bold.ttf", icon: "textformat"),
        NovaPreset(id: "patrickhand", name: "Patrick Hand", detail: "Neat handwriting", file: "Fonts/Open/PatrickHand-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "indieflower", name: "Indie Flower", detail: "Loose handwriting", file: "Fonts/Open/IndieFlower-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "permanentmarker", name: "Permanent Marker", detail: "Thick marker pen", file: "Fonts/Open/PermanentMarker-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "pacifico", name: "Pacifico", detail: "Surf shop script", file: "Fonts/Open/Pacifico-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "lobster", name: "Lobster", detail: "Bold script", file: "Fonts/Open/Lobster-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "bungee", name: "Bungee", detail: "Blocky street sign", file: "Fonts/Open/Bungee-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "bebasneue", name: "Bebas Neue", detail: "Tall clean capitals", file: "Fonts/Open/BebasNeue-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "anton", name: "Anton", detail: "Tall and heavy", file: "Fonts/Open/Anton-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "poppins", name: "Poppins", detail: "Clean and modern", file: "Fonts/Open/Poppins-SemiBold.ttf", icon: "textformat"),
        NovaPreset(id: "montserrat", name: "Montserrat", detail: "Wide and modern", file: "Fonts/Open/Montserrat-Bold.ttf", icon: "textformat"),
        NovaPreset(id: "roboto", name: "Roboto", detail: "Crisp and simple", file: "Fonts/Open/Roboto-Medium.ttf", icon: "textformat"),
        NovaPreset(id: "opensans", name: "Open Sans", detail: "Very easy to read", file: "Fonts/Open/OpenSans-SemiBold.ttf", icon: "textformat"),
        NovaPreset(id: "righteous", name: "Righteous", detail: "Smooth and retro", file: "Fonts/Open/Righteous-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "russoone", name: "Russo One", detail: "Racing game", file: "Fonts/Open/RussoOne-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "blackopsone", name: "Black Ops One", detail: "Army stencil", file: "Fonts/Open/BlackOpsOne-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "audiowide", name: "Audiowide", detail: "Wide and techy", file: "Fonts/Open/Audiowide-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "michroma", name: "Michroma", detail: "Thin and futuristic", file: "Fonts/Open/Michroma-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "monoton", name: "Monoton", detail: "Neon tube lines", file: "Fonts/Open/Monoton-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "rubikglitch", name: "Rubik Glitch", detail: "Broken screen", file: "Fonts/Open/RubikGlitch-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "pressstart2p", name: "Press Start 2P", detail: "Classic arcade", file: "Fonts/Open/PressStart2P-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "vt323", name: "VT323", detail: "Old computer screen", file: "Fonts/Open/VT323-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "silkscreen", name: "Silkscreen", detail: "Tiny pixel capitals", file: "Fonts/Open/Silkscreen-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "jersey10", name: "Jersey 10", detail: "Chunky pixels", file: "Fonts/Open/Jersey10-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "creepster", name: "Creepster", detail: "Horror movie", file: "Fonts/Open/Creepster-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "nosifer", name: "Nosifer", detail: "Dripping blood", file: "Fonts/Open/Nosifer-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "rubikwetpaint", name: "Rubik Wet Paint", detail: "Dripping paint", file: "Fonts/Open/RubikWetPaint-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "pirataone", name: "Pirata One", detail: "Pirate ship", file: "Fonts/Open/PirataOne-Regular.ttf", icon: "textformat"),
        NovaPreset(id: "medievalsharp", name: "MedievalSharp", detail: "Carved in stone", file: "Fonts/Open/MedievalSharp.ttf", icon: "textformat"),
        NovaPreset(id: "unifrakturcook", name: "UnifrakturCook", detail: "Old gothic", file: "Fonts/Open/UnifrakturCook-Bold.ttf", icon: "textformat"),
        // Nova's own.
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
