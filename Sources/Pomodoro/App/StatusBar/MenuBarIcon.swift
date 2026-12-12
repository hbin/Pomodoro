import AppKit

enum MenuBarIconFactory {
    private static let pointSize = NSSize(width: 22, height: 22)

    static func image(
        progress: Double,
        isPaused: Bool,
        isBreak: Bool = false,
        showsRemainingTime: Bool = false
    ) -> NSImage {
        let image = NSImage(size: pointSize)
        for scale in [CGFloat(1), CGFloat(2)] {
            image.addRepresentation(
                bitmapRepresentation(
                    scale: scale,
                    progress: progress,
                    isPaused: isPaused,
                    isBreak: isBreak,
                    showsRemainingTime: showsRemainingTime
                )
            )
        }
        image.isTemplate = true
        return image
    }

    private static func bitmapRepresentation(
        scale: CGFloat,
        progress: Double,
        isPaused: Bool,
        isBreak: Bool,
        showsRemainingTime: Bool
    ) -> NSBitmapImageRep {
        let pixelWidth = Int(pointSize.width * scale)
        let pixelHeight = Int(pointSize.height * scale)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = pointSize

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.cgContext.setShouldAntialias(true)
        draw(
            progress: progress,
            isPaused: isPaused,
            isBreak: isBreak,
            showsRemainingTime: showsRemainingTime
        )
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func draw(
        progress: Double,
        isPaused: Bool,
        isBreak: Bool,
        showsRemainingTime: Bool
    ) {
        let center = CGPoint(x: 11, y: 11)
        let radius: CGFloat = 8.4
        let elapsedProgress = min(max(progress, 0), 1)
        let dialProgress = if showsRemainingTime {
            1 - elapsedProgress
        } else {
            elapsedProgress
        }
        let startAngle = CGFloat(90)
        let darkInk = NSColor.black.withAlphaComponent(0.96)
        let faintInk = NSColor.black.withAlphaComponent(0.55)

        let dialRect = NSRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let track = NSBezierPath(ovalIn: dialRect)
        faintInk.setStroke()
        track.lineWidth = 1.5
        track.stroke()

        if dialProgress > 0 {
            let endAngle = startAngle - CGFloat(dialProgress) * 360
            let arc = NSBezierPath()
            arc.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: endAngle,
                clockwise: true
            )
            arc.lineWidth = 2.15
            arc.lineCapStyle = .round
            darkInk.setStroke()
            arc.stroke()
        }

        if isPaused {
            darkInk.setFill()
            for x in [center.x - 1.8, center.x + 0.45] {
                let bar = NSBezierPath(
                    roundedRect: NSRect(
                        x: x,
                        y: center.y - 3.2,
                        width: 1.35,
                        height: 6.4
                    ),
                    xRadius: 0.45,
                    yRadius: 0.45
                )
                bar.fill()
            }
        } else if isBreak {
            drawCenterSymbol(named: "cup.and.saucer", pointSize: 8, centeredAt: center)
        } else {
            drawCenterSymbol(named: "flame", pointSize: 11, centeredAt: center)
        }
    }

    /// Draws a monochrome SF Symbol as the dial's center glyph. The symbol stays
    /// a template image so the menu bar tints it with its own label color.
    private static func drawCenterSymbol(
        named name: String,
        pointSize: CGFloat,
        centeredAt center: CGPoint
    ) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        guard let source = NSImage(
            systemSymbolName: name,
            accessibilityDescription: nil
        ), let symbol = source.withSymbolConfiguration(configuration) else {
            return
        }
        symbol.isTemplate = true
        let size = symbol.size
        let rect = NSRect(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }
}
