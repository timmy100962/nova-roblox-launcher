import Foundation
import simd

/// Where the game's camera looks, in radians. Nova works it out from the picture alone.
struct SkyCamera: Equatable {
    var yaw = 0.0, pitch = 0.0
    /// Half of Roblox's normal 70 degree view, as a slope.
    static let slope = tan(35 * Double.pi / 180)
    /// The direction a spot in the picture shows: how far around, and the sine of how far up. `x` goes right and `y` up, both as slopes from the middle.
    func direction(_ x: Double, _ y: Double) -> (around: Double, up: Double) {
        (yaw + atan2(x, cos(pitch) - y * sin(pitch)), (y * cos(pitch) + sin(pitch)) / sqrt(x * x + y * y + 1))
    }
    /// The camera that shows this direction at this spot.
    static func showing(_ d: (around: Double, up: Double), _ x: Double, _ y: Double) -> SkyCamera {
        let pitch = asin(min(1, max(-1, d.up * sqrt(x * x + y * y + 1) / hypot(y, 1)))) - atan(y)
        return SkyCamera(yaw: d.around - atan2(x, cos(pitch) - y * sin(pitch)), pitch: pitch)
    }
}

/// Memory that Swift doesn't check on every read, because this runs for every frame of a game.
private final class Grid<T> {
    let at: UnsafeMutablePointer<T>, count: Int
    private let zero: T
    init(_ count: Int, _ zero: T) { self.count = count; self.zero = zero; at = .allocate(capacity: max(1, count)); at.initialize(repeating: zero, count: max(1, count)) }
    func clear() { at.update(repeating: zero, count: count) }
    deinit { at.deallocate() }
}

/// Finds the blue sky in pictures of a game, or the plain gray one of a copy without skies, and follows how the camera turns.
final class SkyFinder {
    /// The picture is judged in squares this many points wide.
    static let cell = 6
    private(set) var camera = SkyCamera(), wide = 0, high = 0
    private var mean = Grid(0, SIMD4<Int16>()), range = Grid(0, UInt8(0)), marks = Grid(0, UInt8(0)), around = Grid(0, SIMD4<UInt16>()), across = Grid(0, SIMD4<Int32>()), stack = Grid(0, Int32(0))
    private var palette: (SIMD4<Int16>, SIMD4<Int16>)?, plain: SIMD4<Int16>?, seen = false, followed = false, turn = (yaw: 0.0, pitch: 0.0)
    // Brightness at half and at an eighth of a point, for the last picture and this one.
    private var fineWide = 0, fineHigh = 0, fine = Grid(0, UInt16(0)), rough = Grid(0, UInt16(0)), lastFine = Grid(0, UInt16(0)), lastRough = Grid(0, UInt16(0))
    /// Which squares are sky (255), and the sky's color around each square with how much of it is sky, as red, green, blue and share.
    var inside: UnsafePointer<UInt8> { UnsafePointer(marks.at) }
    var near: UnsafePointer<SIMD4<UInt16>> { UnsafePointer(around.at) }

    func forget() { palette = nil; plain = nil; seen = false; followed = false }

    /// True when there is sky to draw on. The bytes are BGRA. `gray` is for a copy that switches the games' own skies off.
    func look(_ bytes: UnsafePointer<UInt8>, width: Int, height: Int, row: Int, scale: Int, gray: Bool = false) -> Bool {
        measure(bytes, width, height, row, Self.cell * scale)
        let low = (gray ? find(gray: true) : nil) ?? find()
        shrink(bytes, width, height, row, scale)
        if followed { follow(low) }
        followed = true
        swap(&fine, &lastFine); swap(&rough, &lastRough)
        guard let low else { return false }
        if !seen { seen = true; camera.pitch = low }
        return true
    }

    // MARK: Finding the sky

    private func measure(_ bytes: UnsafePointer<UInt8>, _ width: Int, _ height: Int, _ row: Int, _ step: Int) {
        let w = width / step, h = height / step
        if w != wide || h != high {
            wide = w; high = h; followed = false
            mean = Grid(w * h, .zero); range = Grid(w * h, 0); marks = Grid(w * h, 0); around = Grid(w * h, .zero); across = Grid(w * h, .zero); stack = Grid(w * h, 0)
        }
        // Four lines of every square, sixteen bytes at a time.
        let gap = max(1, step / 4), first = (step - gap * 3) / 2, loads = (step * 4 + 15) / 16, last = step * 4 - 16, share = UInt32(65536 / (loads * 16))
        let mean = mean.at, range = range.at
        for y in 0..<h {
            for x in 0..<w {
                var sum = SIMD8<UInt16>(), low = SIMD16<UInt8>(repeating: 255), high = SIMD16<UInt8>()
                for j in 0..<4 {
                    let line = UnsafeRawPointer(bytes + (y * step + first + j * gap) * row + x * step * 4)
                    for i in 0..<loads {
                        let c = line.loadUnaligned(fromByteOffset: min(i * 16, last), as: SIMD16<UInt8>.self)
                        low = simd_min(low, c); high = simd_max(high, c)
                        sum &+= SIMD8<UInt16>(truncatingIfNeeded: c.lowHalf) &+ SIMD8<UInt16>(truncatingIfNeeded: c.highHalf)
                    }
                }
                let spread = high &- low, all = SIMD4<UInt32>(truncatingIfNeeded: sum.lowHalf) &+ SIMD4<UInt32>(truncatingIfNeeded: sum.highHalf)
                let most = simd_max(simd_max(spread.lowHalf.lowHalf, spread.lowHalf.highHalf), simd_max(spread.highHalf.lowHalf, spread.highHalf.highHalf)) // Close enough to the range of the whole square.
                mean[y * w + x] = SIMD4<Int16>(truncatingIfNeeded: (all &* share) &>> 16)
                range[y * w + x] = max(most.x, most.y, most.z)
            }
        }
    }
    @inline(__always) private func apart(_ a: SIMD4<Int16>, _ b: SIMD4<Int16>) -> Int16 { let d = simd_abs(a &- b); return max(d.x, d.y, d.z) }
    @inline(__always) private func blue(_ c: SIMD4<Int16>) -> Bool { c.x >= c.z + 12 && c.x >= c.y - 4 && c.x > 110 }
    @inline(__always) private func gray(_ c: SIMD4<Int16>) -> Bool { let top = max(c.x, c.y, c.z); return top - min(c.x, c.y, c.z) <= 16 && top > 70 && top < 245 }
    /// Marks the sky, and returns how far up the camera must look for the lowest of it to be the horizon.
    private func find(gray plainly: Bool = false) -> Double? {
        let w = wide, h = high, mean = mean.at, range = range.at, inside = marks.at, stack = stack.at
        marks.clear()
        var waiting = 0, start: Int?
        // It starts near the top, where much of a row is calm and blue.
        for y in 0..<h * 6 / 10 {
            if let start, y >= start + h / 5 { break }
            var calm = 0
            for i in y * w..<(y + 1) * w where plainly ? range[i] < 6 && gray(mean[i]) : range[i] < 16 && blue(mean[i]) { stack[waiting + calm] = Int32(i); calm += 1 }
            guard calm * 100 > w * 6 else { continue }
            start = start ?? y
            var usual = SIMD4<Int16>(0, 0, 0, 255)
            withUnsafeTemporaryAllocation(of: UInt16.self, capacity: 256) { tally in
                for k in 0..<3 {
                    tally.update(repeating: 0)
                    for n in 0..<calm { tally[Int(mean[Int(stack[waiting + n])][k]) & 255] += 1 }
                    var sum = 0, v = 0
                    while v < 255 { sum += Int(tally[v]); if sum * 2 > calm { break }; v += 1 }
                    usual[k] = Int16(v)
                }
            }
            var kept = waiting
            for n in 0..<calm { let i = Int(stack[waiting + n]); if apart(mean[i], usual) < (plainly ? 8 : 34) { inside[i] = 255; stack[kept] = Int32(i); kept += 1 } }
            waiting = kept
        }
        // It goes on as long as the color changes slowly, which clouds do and buildings don't.
        while waiting > 0 {
            waiting -= 1
            let i = Int(stack[waiting]), x = i % w, c = mean[i]
            @inline(__always) func reach(_ n: Int) {
                guard inside[n] == 0, range[n] < (plainly ? 10 : 26) else { return }
                let m = mean[n]
                if plainly ? apart(m, c) < 4 : apart(m, c) < 10 && m.x >= m.z - 6 && m.x >= m.y - 12 && m.x > 90 { inside[n] = 255; stack[waiting] = Int32(n); waiting += 1 }
            }
            if x > 0 { reach(i - 1) }; if x < w - 1 { reach(i + 1) }; if i >= w { reach(i - w) }; if i < w * (h - 1) { reach(i + w) }
        }
        // A real sky gets lighter towards the ground. A blue wall or a menu has one color.
        var rows: [(y: Int, count: Int32, sum: SIMD4<Int32>)] = [], total = 0
        for y in 0..<h {
            var count: Int32 = 0, sum = SIMD4<Int32>()
            for i in y * w..<(y + 1) * w where inside[i] != 0 { count += 1; sum &+= SIMD4<Int32>(truncatingIfNeeded: mean[i]) }
            if count > 0 { rows.append((y, count, sum)); total += Int(count) }
        }
        func color(_ part: ArraySlice<(y: Int, count: Int32, sum: SIMD4<Int32>)>) -> SIMD4<Int16> {
            var sum = SIMD4<Int32>(), count: Int32 = 0
            for r in part { sum &+= r.sum; count += r.count }
            return SIMD4<Int16>(truncatingIfNeeded: sum / max(1, count))
        }
        guard total * 200 > w * h, let last = rows.last(where: { Int($0.count) * 50 > w }) else { marks.clear(); return nil }
        let top = color(rows.prefix(max(1, rows.count / 4))), bottom = color(rows.suffix(max(1, rows.count / 4)))
        if plainly {
            // It is the same everywhere, so a big piece teaches Nova its gray and small ones have to match it.
            // shortcut: a big flat gray wall looks the same, compare more pictures if players see the sky on walls.
            if plain == nil || total * 8 > w * h { guard total * 25 > w * h else { marks.clear(); return nil }; plain = top }
            guard let plain, apart(top, plain) < 14 else { marks.clear(); return nil }
        } else if (bottom &- top).wrappedSum() > 24 { palette = (top, bottom) }
        else {
            // Looking straight up there is little change, so then it has to be a sky Nova already knows.
            guard let palette, (0...4).contains(where: { t in apart(top, palette.0 &+ (palette.1 &- palette.0) &* Int16(t) / 4) < 26 }) else { marks.clear(); return nil }
        }
        surround()
        return -atan((1 - 2 * Double(last.y + 1) / Double(h)) * SkyCamera.slope)
    }
    /// The average sky color in the 7 by 7 squares around each one.
    private func surround() {
        let w = wide, h = high, reach = 3, mean = mean.at, inside = marks.at, across = across.at, around = around.at
        @inline(__always) func value(_ i: Int) -> SIMD4<Int32> { guard inside[i] != 0 else { return .zero }; let m = mean[i]; return SIMD4(Int32(m.z), Int32(m.y), Int32(m.x), 255) }
        for y in 0..<h {
            var sum = SIMD4<Int32>()
            for x in 0..<min(reach, w) { sum &+= value(y * w + x) }
            for x in 0..<w {
                if x + reach < w { sum &+= value(y * w + x + reach) }
                if x > reach { sum &-= value(y * w + x - reach - 1) }
                across[y * w + x] = sum
            }
        }
        for x in 0..<w {
            var sum = SIMD4<Int32>()
            for y in 0..<min(reach, h) { sum &+= across[y * w + x] }
            for y in 0..<h {
                if y + reach < h { sum &+= across[(y + reach) * w + x] }
                if y > reach { sum &-= across[(y - reach - 1) * w + x] }
                around[y * w + x] = SIMD4<UInt16>(truncatingIfNeeded: (sum &* 5370) &>> 10) // 49 squares of 255 become 65525, about all of 16 bits.
            }
        }
    }

    // MARK: Following the camera

    private static let block = 24, reach = 16
    private func shrink(_ bytes: UnsafePointer<UInt8>, _ width: Int, _ height: Int, _ row: Int, _ scale: Int) {
        let step = scale * 2, w = width / step / 4 * 4, h = height / step / 4 * 4
        if w != fineWide || h != fineHigh {
            fineWide = w; fineHigh = h; followed = false
            fine = Grid(w * h, 0); lastFine = Grid(w * h, 0); rough = Grid(w * h / 16, 0); lastRough = Grid(w * h / 16, 0)
        }
        let fine = fine.at, rough = rough.at, next = scale * 4, wide = step * 4
        for y in 0..<h {
            var a = bytes + y * step * row + 1, b = a + scale * row // Green is close to brightness.
            let out = fine + y * w
            for x in 0..<w { out[x] = UInt16(a[0]) &+ UInt16(a[next]) &+ UInt16(b[0]) &+ UInt16(b[next]); a += wide; b += wide }
        }
        for y in 0..<h / 4 { for x in 0..<w / 4 {
            var sum = SIMD4<UInt16>()
            for j in 0..<4 { sum &+= UnsafeRawPointer(fine + (y * 4 + j) * w + x * 4).loadUnaligned(as: SIMD4<UInt16>.self) }
            rough[y * (w / 4) + x] = sum.wrappedSum() / 16
        } }
    }
    /// How different two squares are, or anything above `limit` once it is clear that they differ more.
    @inline(__always) private static func difference(_ a: UnsafePointer<UInt16>, _ b: UnsafePointer<UInt16>, side: Int, row: Int, limit: Int) -> Int {
        var total = 0, y = 0
        while y < side {
            var sum = SIMD8<UInt16>()
            for _ in 0..<8 {
                var x = 0
                while x < side {
                    let p = UnsafeRawPointer(a + y * row + x).loadUnaligned(as: SIMD8<Int16>.self), q = UnsafeRawPointer(b + y * row + x).loadUnaligned(as: SIMD8<Int16>.self)
                    sum &+= SIMD8<UInt16>(truncatingIfNeeded: simd_abs(p &- q)); x += 8
                }
                y += 1
            }
            total += Int(SIMD8<UInt32>(truncatingIfNeeded: sum).wrappedSum())
            if total > limit { return total }
        }
        return total
    }
    private struct Spot { var x, y: Int, sky: Bool, weight: Double }
    /// Spots of the last picture with enough detail to find again: clouds first, then what stands far away under the sky, then anything.
    private func spots() -> [Spot] {
        let w = fineWide, h = fineHigh, b = Self.block, tile = 48, edge = 5, last = lastFine.at
        var clouds: [(Spot, Double)] = [], far: [(Spot, Double)] = [], rest: [(Spot, Double)] = []
        for ty in 0..<max(0, h * 3 / 4 / tile) { for tx in 0..<w / tile {
            var best: (Spot, Double)?
            for part in 0..<4 {
                let x = tx * tile + part % 2 * 24, y = ty * tile + part / 2 * 24
                guard x >= edge, y >= edge, x + b + edge <= w, y + b + edge <= h else { continue }
                var xx = 0, yy = 0, xy = 0, j = 0
                while j < b {
                    var at = last + (y + j) * w + x, i = 0
                    while i < b { let c = Int(at[0]), gx = Int(at[2]) - c, gy = Int(at[2 * w]) - c; xx += gx * gx; yy += gy * gy; xy += gx * gy; at += 2; i += 2 }
                    j += 2
                }
                let half = Double(xx - yy) / 2, corner = Double(xx + yy) / 2 - (half * half + Double(xy) * Double(xy)).squareRoot()
                let i = min(high - 1, (y + b / 2) * 2 / Self.cell) * wide + min(wide - 1, (x + b / 2) * 2 / Self.cell), share = around.at[i].w
                let sky = marks.at[i] != 0 && share > 64000
                guard corner > (sky ? 900 : 60000), best == nil || (sky && !best!.0.sky) || (sky == best!.0.sky && corner > best!.1) else { continue }
                best = (Spot(x: x, y: y, sky: sky, weight: sky ? 3 : share > 0 ? 1.5 : 1), corner)
            }
            guard let best else { continue }
            if best.0.sky { clouds.append(best) } else if best.0.weight > 1 { far.append(best) } else { rest.append(best) }
        } }
        func top(_ list: [(Spot, Double)], _ count: Int) -> [Spot] { list.sorted { $0.1 > $1.1 }.prefix(max(0, count)).map(\.0) }
        let good = top(clouds, 14) + top(far, 14)
        return good + top(rest, 20 - good.count)
    }
    private struct Move { var yaw, pitch, x, y: Double, spot: Spot; var size: Double { hypot(yaw, pitch) } }
    private func follow(_ low: Double?) {
        let w = fineWide, h = fineHigh, b = Self.block, rw = w / 4, rh = h / 4, slope = 2 * SkyCamera.slope / Double(h)
        let fine = fine.at, rough = rough.at, lastFine = lastFine.at, lastRough = lastRough.at
        var moves: [Move] = [], total = 0.0, kept = 0.0
        for s in spots() {
            // Roughly first, on a smaller picture, then exactly.
            let rx = min(rw - 8, max(0, (s.x + b / 2) / 4 - 4)), ry = min(rh - 8, max(0, (s.y + b / 2) / 4 - 4)), old = lastRough + ry * rw + rx
            var best = (cost: Self.difference(old, rough + ry * rw + rx, side: 8, row: rw, limit: .max), x: 0, y: 0)
            for y in max(0, ry - Self.reach)...min(rh - 8, ry + Self.reach) { for x in max(0, rx - Self.reach)...min(rw - 8, rx + Self.reach) {
                let extra = abs(x - rx) + abs(y - ry), cost = Self.difference(old, rough + y * rw + x, side: 8, row: rw, limit: best.cost) + extra
                if cost < best.cost { best = (cost, x - rx, y - ry) }
            } }
            let cx = s.x + best.x * 4, cy = s.y + best.y * 4, side = 9, middle = 4, before = lastFine + s.y * w + s.x
            guard cx >= 5, cy >= 5, cx + b + 5 <= w, cy + b + 5 <= h else { continue }
            withUnsafeTemporaryAllocation(of: Int.self, capacity: side * side) { costs in
                var at = 0
                for i in 0..<side * side {
                    costs[i] = Self.difference(before, fine + (cy + i / side - middle) * w + cx + i % side - middle, side: b, row: w, limit: .max)
                    if costs[i] < costs[at] { at = i }
                }
                let i = at % side, j = at / side
                guard i > 0, i < side - 1, j > 0, j < side - 1, costs[at] < b * b * (s.sky ? 8 : 40) else { return }
                total += s.weight
                if costs[at] == 0, cx + i == s.x + middle, cy + j == s.y + middle { kept += s.weight; return } // A button, or nothing moved at all.
                func part(_ a: Int, _ c: Int) -> Double { let m = Double(max(a, c) - costs[at]); return m <= 0 ? 0 : Double(a - c) / (2 * m) } // Between two spots, for differences that grow in a straight line.
                let dx = Double(cx + i - middle - s.x) + part(costs[at - 1], costs[at + 1]), dy = Double(cy + j - middle - s.y) + part(costs[at - side], costs[at + side])
                let x = (Double(s.x + b / 2) - Double(w) / 2) * slope, y = (Double(h) / 2 - Double(s.y + b / 2)) * slope
                let next = SkyCamera.showing(camera.direction(x, y), x + dx * slope, y - dy * slope)
                moves.append(Move(yaw: next.yaw - camera.yaw, pitch: next.pitch - camera.pitch, x: x, y: y, spot: s))
            }
        }
        // Buttons stay exactly the same while the game moves behind them, so what's left has to be enough to go by.
        let left = moves.reduce(0) { $0 + $1.spot.weight }
        // When a quick turn blurs everything together, the camera most likely goes on as it did.
        func lost() { turn = (turn.yaw * 0.9, turn.pitch * 0.9); camera.yaw += turn.yaw; camera.pitch = min(1.5, max(-1.5, camera.pitch + turn.pitch)) }
        if kept > total * 0.7, kept > 0 { turn = (0, 0); return }
        guard moves.count >= 3, left > total * 0.3 else { return lost() }
        let clouds = moves.filter(\.spot.sky)
        if clouds.count >= 3 { moves = clouds } else {
            // Walking makes things grow away from the middle. That isn't a turn, so it's taken out.
            var grow: [Double] = []
            for (i, a) in moves.enumerated() { for b in moves[..<i] where abs(a.x - b.x) > 0.3 { grow.append((a.yaw - b.yaw) / (a.x - b.x)) } }
            grow.sort()
            if !grow.isEmpty, case let g = grow[grow.count / 2], abs(g) < 0.03 { for i in moves.indices { moves[i].yaw -= g * moves[i].x } }
        }
        var best: (weight: Double, group: [Move]) = (0, [])
        for m in moves {
            let close = 0.002 + 0.15 * m.size, group = moves.filter { hypot($0.yaw - m.yaw, $0.pitch - m.pitch) < close }, weight = group.reduce(0) { $0 + $1.spot.weight }
            if weight > best.weight { best = (weight, group) }
        }
        guard best.group.count >= 3 else { return lost() }
        // Close things move less than the sky when the camera circles the player, so without clouds the ones that moved most count.
        let sorted = best.group.sorted { $0.size < $1.size }, n = sorted.count, part = clouds.count >= 3 ? sorted[n / 4..<max(n / 4 + 1, n * 3 / 4)] : sorted[n / 2..<max(n / 2 + 1, n * 9 / 10)]
        let yaw = part.reduce(0) { $0 + $1.yaw } / Double(part.count), pitch = part.reduce(0) { $0 + $1.pitch } / Double(part.count)
        camera.yaw += yaw; camera.pitch += pitch; turn = (yaw, pitch)
        // The horizon can't be above the lowest sky, so small mistakes don't add up. Buildings can hide it, so it's pulled down only slowly, and only while things move.
        if let low, hypot(yaw, pitch) > 0.0008 { camera.pitch += (low - camera.pitch) * (low > camera.pitch ? 0.05 : 0.004) }
        camera.pitch = min(1.5, max(-1.5, camera.pitch)); camera.yaw.formTruncatingRemainder(dividingBy: 2 * .pi)
    }
}
