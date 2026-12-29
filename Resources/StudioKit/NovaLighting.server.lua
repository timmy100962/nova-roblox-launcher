-- Optional. Place in ServerScriptService only in an experience you own.
-- Nova exports your selected preset here. Original leaves Lighting unchanged.
local PRESET = "Original"
local Lighting = game:GetService("Lighting")
local presets = {
    Aurora = { tint = Color3.fromRGB(172, 157, 255), ambient = Color3.fromRGB(80, 92, 135),
        brightness = 2, exposure = 0.1, saturation = 0.12, contrast = 0.05, bloom = 0.35, rays = 0.06 },
    Neon = { tint = Color3.fromRGB(255, 164, 226), ambient = Color3.fromRGB(78, 65, 115),
        brightness = 1.8, exposure = 0.15, saturation = 0.35, contrast = 0.15, bloom = 0.65, rays = 0.02 },
    Retro = { tint = Color3.fromRGB(255, 222, 180), ambient = Color3.fromRGB(95, 80, 70),
        brightness = 2, exposure = 0, saturation = -0.18, contrast = 0.22, bloom = 0.12, rays = 0.02 },
    Sunset = { tint = Color3.fromRGB(255, 187, 127), ambient = Color3.fromRGB(135, 91, 77),
        brightness = 2.2, exposure = 0.15, saturation = 0.16, contrast = 0.08, bloom = 0.3, rays = 0.12 },
    Arctic = { tint = Color3.fromRGB(176, 225, 255), ambient = Color3.fromRGB(91, 119, 150),
        brightness = 2.4, exposure = 0.1, saturation = -0.08, contrast = 0.06, bloom = 0.28, rays = 0.08 },
    Dream = { tint = Color3.fromRGB(235, 190, 255), ambient = Color3.fromRGB(110, 87, 140),
        brightness = 2, exposure = 0.2, saturation = 0.1, contrast = -0.1, bloom = 0.6, rays = 0.05 },
    Noir = { tint = Color3.fromRGB(230, 230, 230), ambient = Color3.fromRGB(75, 75, 85),
        brightness = 1.7, exposure = -0.1, saturation = -1, contrast = 0.28, bloom = 0.1, rays = 0.03 },
    Vibrant = { tint = Color3.fromRGB(255, 245, 226), ambient = Color3.fromRGB(105, 105, 105),
        brightness = 2.3, exposure = 0.1, saturation = 0.3, contrast = 0.12, bloom = 0.3, rays = 0.08 },
}
local p = presets[PRESET]
if not p then return end
Lighting.Ambient = p.ambient
Lighting.Brightness = p.brightness
Lighting.ExposureCompensation = p.exposure
local color = Instance.new("ColorCorrectionEffect")
color.Name = "NovaColor"
color.TintColor = p.tint; color.Saturation = p.saturation; color.Contrast = p.contrast
color.Parent = Lighting
local bloom = Instance.new("BloomEffect")
bloom.Name = "NovaBloom"; bloom.Intensity = p.bloom; bloom.Size = 24; bloom.Threshold = 1
bloom.Parent = Lighting
local rays = Instance.new("SunRaysEffect")
rays.Name = "NovaRays"; rays.Intensity = p.rays; rays.Spread = 0.85
rays.Parent = Lighting
