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
        } else {
            darkInk.setStroke()
            (isBreak ? restPath() : candlePath()).stroke()
        }
    }

    private static func restPath() -> NSBezierPath {
        let path = NSBezierPath()
        path.lineWidth = 0.8
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        path.appendOval(in: NSRect(x: 7.6, y: 12, width: 6.4, height: 2.2))

        path.move(to: CGPoint(x: 7.6, y: 13.1))
        path.curve(
            to: CGPoint(x: 10.8, y: 8.9),
            controlPoint1: CGPoint(x: 7.8, y: 9.9),
            controlPoint2: CGPoint(x: 8.5, y: 8.9)
        )
        path.curve(
            to: CGPoint(x: 14, y: 13.1),
            controlPoint1: CGPoint(x: 13.1, y: 8.9),
            controlPoint2: CGPoint(x: 13.8, y: 9.9)
        )

        path.move(to: CGPoint(x: 14, y: 12.4))
        path.curve(
            to: CGPoint(x: 13.6, y: 10.7),
            controlPoint1: CGPoint(x: 16.4, y: 13.5),
            controlPoint2: CGPoint(x: 16.1, y: 10.9)
        )

        path.move(to: CGPoint(x: 8, y: 10.2))
        path.curve(
            to: CGPoint(x: 10.9, y: 7.5),
            controlPoint1: CGPoint(x: 4.5, y: 9.9),
            controlPoint2: CGPoint(x: 5.8, y: 7.5)
        )
        path.curve(
            to: CGPoint(x: 13.7, y: 10.2),
            controlPoint1: CGPoint(x: 16, y: 7.5),
            controlPoint2: CGPoint(x: 17.4, y: 9.9)
        )
        return path
    }

    private static func candlePath() -> NSBezierPath {
        let path = NSBezierPath()
        path.lineWidth = 1
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        path.move(to: CGPoint(x: 10.6, y: 15.9))
        path.curve(
            to: CGPoint(x: 7.9, y: 9.7),
            controlPoint1: CGPoint(x: 10.1, y: 13.2),
            controlPoint2: CGPoint(x: 7.9, y: 12.2)
        )
        path.curve(
            to: CGPoint(x: 14.1, y: 9.7),
            controlPoint1: CGPoint(x: 7.9, y: 5.2),
            controlPoint2: CGPoint(x: 14.1, y: 5.2)
        )
        path.curve(
            to: CGPoint(x: 10.6, y: 15.9),
            controlPoint1: CGPoint(x: 14.1, y: 12),
            controlPoint2: CGPoint(x: 12.7, y: 14.4)
        )
        path.close()

        path.move(to: CGPoint(x: 11, y: 6.35))
        path.curve(
            to: CGPoint(x: 11, y: 11.2),
            controlPoint1: CGPoint(x: 8.9, y: 7.1),
            controlPoint2: CGPoint(x: 9.5, y: 9.3)
        )
        path.curve(
            to: CGPoint(x: 11, y: 6.35),
            controlPoint1: CGPoint(x: 12.5, y: 9.6),
            controlPoint2: CGPoint(x: 13.1, y: 7.1)
        )
        path.close()
        return path
    }
}
