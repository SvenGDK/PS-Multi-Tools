import Foundation

extension Picture {
    /// The picture with sides of at most `maxSide` pixels, made smaller by a whole number. Large pictures need a lot of memory, and a page shows only a part of
    /// their pixels. Colors count as much as they can be seen, so transparent parts leave no dark edges.
    func smaller(_ maxSide: Int) -> Picture {
        let step = (max(width, height) + maxSide - 1) / maxSide
        if step <= 1 { return self }
        let newWidth = max(1, width / step)
        let newHeight = max(1, height / step)
        var pixels = [UInt32](repeating: 0, count: newWidth * newHeight)
        shrinkInto(&pixels, newWidth, 0, step)
        return Picture(width: newWidth, height: newHeight, argb: pixels)
    }

    /// Writes the mean color of each square of `step` x `step` pixels into the result, which has lines of `lineWidth` pixels, from line `firstLine` on. So a large
    /// picture can be made smaller strip by strip. Very wide or high pictures can have fewer pixels than a square on their short side.
    func shrinkInto(_ result: inout [UInt32], _ lineWidth: Int, _ firstLine: Int, _ step: Int) {
        let lines = min((height + step - 1) / step, result.count / lineWidth - firstLine)
        if lines <= 0 { return }
        let width = width
        let height = height
        result.withUnsafeMutableBufferPointer { result in
            let target = result.baseAddress! + firstLine * lineWidth
            argb.withUnsafeBufferPointer { source in
                inParallel(lines, pixels: width * height) { y in
                    let rows = y * step..<min(y * step + step, height)
                    for x in 0..<lineWidth {
                        let columns = min(x * step, width)..<min(x * step + step, width)
                        target[y * lineWidth + x] = meanColor(source, rows, columns, width)
                    }
                }
            }
        }
    }
}

private func meanColor(_ source: UnsafeBufferPointer<UInt32>, _ rows: Range<Int>, _ columns: Range<Int>, _ width: Int) -> UInt32 {
    var alpha: UInt64 = 0
    var red: UInt64 = 0
    var green: UInt64 = 0
    var blue: UInt64 = 0
    for row in rows {
        for i in row * width + columns.lowerBound..<row * width + columns.upperBound {
            let pixel = UInt64(source[i])
            let part = pixel >> 24
            alpha &+= part
            red &+= (pixel >> 16 & 255) &* part
            green &+= (pixel >> 8 & 255) &* part
            blue &+= (pixel & 255) &* part
        }
    }
    if alpha == 0 { return 0 }
    let count = UInt64(rows.count * columns.count)
    let half = alpha / 2
    red = (red + half) / alpha
    green = (green + half) / alpha
    blue = (blue + half) / alpha
    alpha = (alpha + count / 2) / count
    return UInt32(truncatingIfNeeded: alpha << 24 | red << 16 | green << 8 | blue)
}
