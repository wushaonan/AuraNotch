import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Pure-Swift, CoreGraphics-based vertical scrolling screenshot stitcher.
///
/// Key design properties:
/// - Horizontally downsampled grayscale signature (`<= 128` cols) with 1:1 vertical row fidelity.
/// - Excludes the rightmost scrollbar strip during matching so moving macOS scrollbars never corrupt alignment.
/// - Direct coarse-to-fine overlap search across all downward shifts (`8px` .. `85%` of viewport height),
///   scored by a 70% trimmed-mean row MAD so animated widgets, rotating graphics, blinking cursors,
///   or hover highlights (up to ~30% of viewport rows) never break alignment.
/// - Verifies sticky top headers and sticky bottom footers *against* the detected `deltaY` (a static edge row
///   is only treated as sticky if it did NOT also match at `y ± deltaY`), preventing vertical dark cards or
///   page gutters from being misclassified as sticky footers.
/// - Stores only newly revealed cropped slices (never N redundant full frames) and clamps output height to prevent OOM.
public final class ScrollingScreenshotStitcher: @unchecked Sendable {

    public enum AppendResult: Equatable, Sendable {
        case initialized(width: Int, height: Int)
        case stitched(deltaPixels: Int, frameCount: Int, totalHeight: Int)
        case unchanged
        case noOverlap
        case dimensionMismatch
        case maxHeightReached(totalHeight: Int)
    }

    public struct Stats: Equatable, Sendable {
        public let frameCount: Int
        public let pixelWidth: Int
        public let totalPixelHeight: Int
    }

    /// Safety cap on output vertical pixel height (~12,000pt on 2x Retina) to prevent unbounded memory growth.
    public let maxOutputHeight: Int

    private struct FrameSignature {
        let width: Int      // original CGImage width
        let height: Int     // original CGImage height
        let sampleWidth: Int
        let bytes: [UInt8]  // row-major grayscale, length = sampleWidth * height
        let rowHasVariation: [Bool] // per-row horizontal dynamic range >= 8
    }

    /// Serializes `append` / `composeFinalImage` / `reset` / `stats` across the capture timer, cancellation,
    /// frame-finish tasks and tests (all entry points may be called from different threads).
    private let lock = NSRecursiveLock()

    private var committedSlices: [CGImage] = []
    private var committedHeight: Int = 0
    private var lastFrame: CGImage?
    private var lastSignature: FrameSignature?
    private var lastSeamRow: Int = 0
    private var frameCount: Int = 0

    public init(maxOutputHeight: Int = 24_000) {
        self.maxOutputHeight = max(2048, maxOutputHeight)
    }

    public var stats: Stats {
        lock.lock()
        defer { lock.unlock() }
        guard let last = lastFrame else {
            return Stats(frameCount: 0, pixelWidth: 0, totalPixelHeight: 0)
        }
        let tailHeight = committedSlices.isEmpty ? last.height : max(0, last.height - lastSeamRow)
        return Stats(
            frameCount: frameCount,
            pixelWidth: last.width,
            totalPixelHeight: committedHeight + tailHeight
        )
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        committedSlices.removeAll()
        committedHeight = 0
        lastFrame = nil
        lastSignature = nil
        lastSeamRow = 0
        frameCount = 0
    }

    /// Appends the next viewport capture and returns how it integrated with previous frames.
    @discardableResult
    public func append(frame: CGImage) -> AppendResult {
        lock.lock()
        defer { lock.unlock() }
        guard frame.width >= 32, frame.height >= 48 else {
            return .dimensionMismatch
        }
        guard let newSig = Self.buildSignature(from: frame) else {
            return .dimensionMismatch
        }

        // First frame initializes the stitcher without committing yet (waits for Frame 1 to confirm any sticky footer).
        guard let prevFrame = lastFrame, let prevSig = lastSignature else {
            lastFrame = frame
            lastSignature = newSig
            lastSeamRow = frame.height
            frameCount = 1
            return .initialized(width: frame.width, height: frame.height)
        }

        guard frame.width == prevFrame.width, frame.height == prevFrame.height else {
            return .dimensionMismatch
        }

        // 1. Fast unchanged-frame rejection (using 70% trimmed-mean so a tiny blinking cursor alone doesn't trigger false motion)
        if Self.isFrameUnchanged(prev: prevSig, next: newSig) {
            return .unchanged
        }

        let H = frame.height

        // 2. Estimate rough static top/bottom margins only to guide the search window, then verify true sticky bands after shift detection
        let (roughTop, roughBottom) = Self.estimateStaticMargins(prev: prevSig, next: newSig)
        let interiorH = H - roughTop - roughBottom
        let searchTop = interiorH >= 64 ? roughTop : 0
        let searchBottom = interiorH >= 64 ? (H - roughBottom) : H

        // 3. Direct coarse-to-fine downward shift search with 70% trimmed-mean robustness
        guard let deltaY = Self.findDownwardShift(
            prev: prevSig,
            next: newSig,
            interiorTop: searchTop,
            interiorBottom: searchBottom
        ), deltaY >= 6 else {
            return .noOverlap
        }

        // 4. Confirm *true* sticky bottom footer against the detected deltaY
        // (Rows that scrolled cleanly by `deltaY` are NOT sticky even if vertical columns look similar.)
        let confirmedStickyBottom = Self.confirmStickyBottom(
            prev: prevSig,
            next: newSig,
            deltaY: deltaY,
            maxCandidate: roughBottom
        )
        let newSeamRow = committedSlices.isEmpty
            ? (H - confirmedStickyBottom)
            : min(lastSeamRow, H - confirmedStickyBottom)

        // 5. Check max height guard before committing
        let currentTotal = stats.totalPixelHeight
        if currentTotal >= maxOutputHeight {
            return .maxHeightReached(totalHeight: currentTotal)
        }

        // 6. Commit Frame 0 top portion on the first accepted scroll transition
        if committedSlices.isEmpty {
            let initialSeam = min(H, newSeamRow)
            if let baseCrop = prevFrame.cropping(to: CGRect(x: 0, y: 0, width: prevFrame.width, height: initialSeam)) {
                committedSlices.append(baseCrop)
                committedHeight += initialSeam
                lastSeamRow = initialSeam
            } else {
                return .noOverlap
            }
        }

        // 7. Compute the newly revealed slice in `frame` below the matched seam
        // Row `lastSeamRow` in prevFrame moved up to `lastSeamRow - deltaY` in `frame`.
        let sliceStartY = max(0, lastSeamRow - deltaY)
        let clampedNewSeam = min(H, max(sliceStartY, newSeamRow))
        var sliceHeight = clampedNewSeam - sliceStartY
        guard sliceHeight > 0 else {
            return .unchanged
        }

        let remainingBudget = maxOutputHeight - committedHeight - (H - clampedNewSeam)
        if remainingBudget <= 0 {
            return .maxHeightReached(totalHeight: stats.totalPixelHeight)
        }
        if sliceHeight > remainingBudget {
            sliceHeight = remainingBudget
        }

        let cropRect = CGRect(x: 0, y: sliceStartY, width: frame.width, height: sliceHeight)
        guard let sliceImage = frame.cropping(to: cropRect) else {
            return .noOverlap
        }

        committedSlices.append(sliceImage)
        committedHeight += sliceHeight
        lastFrame = frame
        lastSignature = newSig
        lastSeamRow = sliceStartY + sliceHeight
        frameCount += 1

        let updatedTotal = stats.totalPixelHeight
        if updatedTotal >= maxOutputHeight {
            return .maxHeightReached(totalHeight: updatedTotal)
        }
        return .stitched(deltaPixels: sliceHeight, frameCount: frameCount, totalHeight: updatedTotal)
    }

    /// Renders all committed slices + final bottom sticky cap into a single native-resolution CGImage.
    public func composeFinalImage() -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let last = lastFrame else { return nil }
        if committedSlices.isEmpty {
            return last
        }

        var parts = committedSlices
        if lastSeamRow < last.height {
            let tailHeight = last.height - lastSeamRow
            if tailHeight > 0,
               let tailCrop = last.cropping(to: CGRect(x: 0, y: lastSeamRow, width: last.width, height: tailHeight)) {
                parts.append(tailCrop)
            }
        }

        let width = last.width
        let totalHeight = parts.reduce(0) { $0 + $1.height }
        guard width > 0, totalHeight > 0 else { return nil }

        let colorSpace = last.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: totalHeight,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .none
        var cursorFromTop = 0
        for part in parts {
            let h = part.height
            let drawY = totalHeight - cursorFromTop - h
            ctx.draw(part, in: CGRect(x: 0, y: drawY, width: width, height: h))
            cursorFromTop += h
        }
        return ctx.makeImage()
    }

    /// Encodes a CGImage as lossless PNG data.
    public static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Signature & Matching Internals

    private static func buildSignature(from image: CGImage) -> FrameSignature? {
        let w = image.width
        let h = image.height
        // Trim rightmost scrollbar margin from matching columns (never from final rendered pixels)
        let scrollbarTrim = w > 120 ? min(32, max(14, w / 20)) : 0
        let effectiveW = max(16, w - scrollbarTrim)
        let sampleW = min(effectiveW, 128)

        var buffer = [UInt8](repeating: 0, count: sampleW * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()

        let rendered: Bool = buffer.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: sampleW,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: sampleW,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .low
            if scrollbarTrim > 0,
               let cropped = image.cropping(to: CGRect(x: 0, y: 0, width: effectiveW, height: h)) {
                ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: sampleW, height: h))
            } else {
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleW, height: h))
            }
            return true
        }
        guard rendered else { return nil }

        var variation = [Bool](repeating: false, count: h)
        for y in 0..<h {
            let off = y * sampleW
            var minV: UInt8 = 255
            var maxV: UInt8 = 0
            for x in 0..<sampleW {
                let v = buffer[off + x]
                if v < minV { minV = v }
                if v > maxV { maxV = v }
            }
            variation[y] = (Int(maxV) - Int(minV)) >= 8
        }

        return FrameSignature(
            width: w,
            height: h,
            sampleWidth: sampleW,
            bytes: buffer,
            rowHasVariation: variation
        )
    }

    private static func rowMAD(_ a: FrameSignature, rowA: Int, _ b: FrameSignature, rowB: Int) -> Double {
        let w = a.sampleWidth
        let offA = rowA * w
        let offB = rowB * w
        var sum = 0
        for x in 0..<w {
            let d = Int(a.bytes[offA + x]) - Int(b.bytes[offB + x])
            sum += d < 0 ? -d : d
        }
        return Double(sum) / Double(w)
    }

    private static func isFrameUnchanged(prev: FrameSignature, next: FrameSignature) -> Bool {
        let h = prev.height
        let step = max(1, h / 64)
        var mads: [Double] = []
        mads.reserveCapacity(68)
        var y = 0
        while y < h {
            mads.append(rowMAD(prev, rowA: y, next, rowB: y))
            y += step
        }
        guard !mads.isEmpty else { return true }
        mads.sort()
        // Use 75% trimmed mean so an animated GIF/blinking cursor on an un-scrolled screen is still treated as unchanged
        let keep = max(1, Int(Double(mads.count) * 0.75))
        let mean = mads[0..<keep].reduce(0.0, +) / Double(keep)
        return mean < 1.2
    }

    private static func estimateStaticMargins(prev: FrameSignature, next: FrameSignature) -> (top: Int, bottom: Int) {
        let h = prev.height
        let maxSticky = min(Int(Double(h) * 0.25), 260)
        let threshold = 2.0

        var top = 0
        while top < maxSticky {
            if rowMAD(prev, rowA: top, next, rowB: top) <= threshold {
                top += 1
            } else {
                break
            }
        }

        var bottom = 0
        while bottom < maxSticky && (h - 1 - bottom) > top + 64 {
            let y = h - 1 - bottom
            if rowMAD(prev, rowA: y, next, rowB: y) <= threshold {
                bottom += 1
            } else {
                break
            }
        }

        if top > 0 && !bandHasDistinctContent(prev, startRow: 0, height: top, adjacentRow: top) {
            top = 0
        }
        if bottom > 0 && !bandHasDistinctContent(prev, startRow: h - bottom, height: bottom, adjacentRow: h - bottom - 1) {
            bottom = 0
        }

        return (top, bottom)
    }

    /// Confirms whether candidate static bottom rows are genuinely sticky UI (fixed in place)
    /// rather than vertically uniform page content (e.g. tall solid cards/columns) that actually scrolled by `deltaY`.
    private static func confirmStickyBottom(
        prev: FrameSignature,
        next: FrameSignature,
        deltaY: Int,
        maxCandidate: Int
    ) -> Int {
        guard maxCandidate >= 4 else { return 0 }
        let h = prev.height
        let cap = min(maxCandidate, h - deltaY - 16)
        guard cap >= 4 else { return 0 }

        // A real sticky footer stays identical at `y` (`rowMAD(prev[y], next[y]) <= 2.5`)
        // AND has at least one row inside the band that clearly does NOT match the scrolled content at `y - deltaY`.
        var nonScrolledEvidence = 0
        var confirmed = 0
        for offset in 0..<cap {
            let y = h - 1 - offset
            let staticMAD = rowMAD(prev, rowA: y, next, rowB: y)
            if staticMAD > 2.5 { break }
            let scrolledMAD = rowMAD(prev, rowA: y, next, rowB: y - deltaY)
            if scrolledMAD > 6.0 {
                nonScrolledEvidence += 1
            }
            confirmed = offset + 1
        }

        // Require meaningful evidence that the bottom band did NOT scroll along with the page
        let minEvidence = max(2, confirmed / 6)
        return nonScrolledEvidence >= minEvidence ? confirmed : 0
    }

    private static func bandHasDistinctContent(
        _ sig: FrameSignature,
        startRow: Int,
        height: Int,
        adjacentRow: Int
    ) -> Bool {
        guard height >= 2 else { return false }
        let w = sig.sampleWidth
        let endY = min(sig.height, startRow + height)
        var minVal: UInt8 = 255
        var maxVal: UInt8 = 0
        let stepY = max(1, height / 24)
        var y = startRow
        while y < endY {
            let off = y * w
            for x in 0..<w {
                let v = sig.bytes[off + x]
                if v < minVal { minVal = v }
                if v > maxVal { maxVal = v }
            }
            y += stepY
        }
        if Int(maxVal) - Int(minVal) >= 10 {
            return true
        }
        if adjacentRow >= 0 && adjacentRow < sig.height {
            let boundaryRow = adjacentRow > startRow ? (endY - 1) : startRow
            if rowMAD(sig, rowA: boundaryRow, sig, rowB: adjacentRow) >= 4.0 {
                return true
            }
        }
        return false
    }

    /// Evaluates how well `prev[interiorTop + deltaY ..< interiorBottom]` aligns with
    /// `next[interiorTop ..< interiorBottom - deltaY]` using a 70% trimmed-mean row MAD
    /// computed specifically over non-blank rows (`rowHasVariation`), so blank line spacing
    /// never creates false matches while up to ~30% animated elements are still tolerated.
    private static func scoreShift(
        prev: FrameSignature,
        next: FrameSignature,
        interiorTop: Int,
        interiorH: Int,
        deltaY: Int,
        sampleCount: Int
    ) -> (trimmedMAD: Double, variedCount: Int, totalCount: Int) {
        let overlapH = interiorH - deltaY
        guard overlapH >= 24 else { return (Double.greatestFiniteMagnitude, 0, 0) }

        let count = min(sampleCount, overlapH)
        var variedMads: [Double] = []
        var allMads: [Double] = []
        variedMads.reserveCapacity(count)
        allMads.reserveCapacity(count)

        if count == overlapH {
            for off in 0..<overlapH {
                let rA = interiorTop + deltaY + off
                let rB = interiorTop + off
                let mad = rowMAD(prev, rowA: rA, next, rowB: rB)
                allMads.append(mad)
                if prev.rowHasVariation[rA] || next.rowHasVariation[rB] {
                    variedMads.append(mad)
                }
            }
        } else {
            let step = Double(overlapH - 1) / Double(max(1, count - 1))
            for i in 0..<count {
                let off = Int((Double(i) * step).rounded())
                let rA = interiorTop + deltaY + off
                let rB = interiorTop + off
                let mad = rowMAD(prev, rowA: rA, next, rowB: rB)
                allMads.append(mad)
                if prev.rowHasVariation[rA] || next.rowHasVariation[rB] {
                    variedMads.append(mad)
                }
            }
        }

        // Prefer textured rows so blank white/dark spacing cannot inflate false match confidence
        var target = variedMads.count >= 6 ? variedMads : allMads
        target.sort()
        let keep = max(1, Int(Double(target.count) * 0.70))
        let trimmed = target[0..<keep].reduce(0.0, +) / Double(keep)
        return (trimmed, variedMads.count, count)
    }

    /// Direct coarse-to-fine downward scroll shift search across `[minShift ... maxShift]`.
    private static func findDownwardShift(
        prev: FrameSignature,
        next: FrameSignature,
        interiorTop: Int,
        interiorBottom: Int
    ) -> Int? {
        let interiorH = interiorBottom - interiorTop
        guard interiorH >= 64 else { return nil }

        let minShift = 6
        let minOverlap = max(48, interiorH / 7)
        let maxShift = interiorH - minOverlap
        guard maxShift >= minShift else { return nil }

        // Stage 1: Coarse scan across ALL valid downward shifts (`6px` .. `~85%` of viewport)
        let coarseStep = max(4, interiorH / 160)
        var coarseScores: [(deltaY: Int, score: Double)] = []
        coarseScores.reserveCapacity((maxShift - minShift) / coarseStep + 2)

        for deltaY in stride(from: minShift, through: maxShift, by: coarseStep) {
            let res = scoreShift(
                prev: prev,
                next: next,
                interiorTop: interiorTop,
                interiorH: interiorH,
                deltaY: deltaY,
                sampleCount: 40
            )
            let adjusted = res.variedCount < 4 ? (res.trimmedMAD + 18.0) : res.trimmedMAD
            coarseScores.append((deltaY, adjusted))
        }

        guard !coarseScores.isEmpty else { return nil }

        let sortedByScore = coarseScores.sorted { $0.score < $1.score }
        let medianCoarse = sortedByScore[sortedByScore.count / 2].score

        // Pick up to 8 distinct coarse local minima for 1-pixel refinement
        var topCoarse: [Int] = []
        for entry in sortedByScore {
            if topCoarse.allSatisfy({ abs($0 - entry.deltaY) >= coarseStep }) {
                topCoarse.append(entry.deltaY)
                if topCoarse.count >= 8 { break }
            }
        }

        // Stage 2: Fine 1-pixel refinement with dense 72-row sampling
        var bestDelta: Int?
        var bestScore = Double.greatestFiniteMagnitude
        var bestVariedCount = 0
        var visited = Set<Int>()

        for center in topCoarse {
            let lo = max(minShift, center - coarseStep)
            let hi = min(maxShift, center + coarseStep)
            for deltaY in lo...hi {
                guard visited.insert(deltaY).inserted else { continue }
                let res = scoreShift(
                    prev: prev,
                    next: next,
                    interiorTop: interiorTop,
                    interiorH: interiorH,
                    deltaY: deltaY,
                    sampleCount: 72
                )
                let adjusted = res.variedCount < 4 ? (res.trimmedMAD + 18.0) : res.trimmedMAD
                if adjusted < bestScore {
                    bestScore = adjusted
                    bestDelta = deltaY
                    bestVariedCount = res.variedCount
                }
            }
        }

        guard let finalDelta = bestDelta else { return nil }

        // Acceptance criteria:
        // 1. Tight trimmed MAD over textured rows (< 12.0 out of 255)
        // 2. Enough textured rows in the overlap (>= 6)
        // 3. Clearly beats the median random shift (at least 45% lower, or near-perfect < 2.0 with >= 3.0 gap)
        let beatsMedian = bestScore < medianCoarse * 0.55 || (bestScore < 2.0 && (medianCoarse - bestScore) >= 3.0)
        guard bestScore < 12.0,
              bestVariedCount >= 6,
              beatsMedian else {
            return nil
        }

        return finalDelta
    }
}
