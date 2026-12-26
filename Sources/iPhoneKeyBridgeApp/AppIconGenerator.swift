import Foundation
import AppKit
import CoreGraphics

/// 原生绘制高清图标（用于 iOS PWA 添加到主屏幕的 apple-touch-icon 及菜单栏视觉）
enum AppIconGenerator {
    static let cachedTouchIconPNG: Data? = renderIconPNG(size: 180)

    static func renderIconPNG(size: Int) -> Data? {
        let width = size
        let height = size
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let s = CGFloat(size)

        // 圆角深蓝渐变背景
        let radius = s * 0.22
        let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(bgPath)
        ctx.clip()

        let colors = [
            CGColor(red: 0.09, green: 0.24, blue: 0.58, alpha: 1.0),
            CGColor(red: 0.04, green: 0.10, blue: 0.24, alpha: 1.0)
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: s),
                end: CGPoint(x: s, y: 0),
                options: []
            )
        }

        // 键盘外框
        let kbW = s * 0.68
        let kbH = s * 0.40
        let kbX = (s - kbW) / 2
        let kbY = s * 0.22
        let kbRect = CGRect(x: kbX, y: kbY, width: kbW, height: kbH)
        let kbPath = CGPath(roundedRect: kbRect, cornerWidth: s * 0.06, cornerHeight: s * 0.06, transform: nil)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.94))
        ctx.addPath(kbPath)
        ctx.fillPath()

        // 键帽小块
        ctx.setFillColor(CGColor(red: 0.10, green: 0.22, blue: 0.48, alpha: 0.85))
        let rows = 3
        let cols = 6
        let padX = kbW * 0.09
        let padY = kbH * 0.16
        let gapX = kbW * 0.035
        let gapY = kbH * 0.10
        let keyW = (kbW - padX * 2 - gapX * CGFloat(cols - 1)) / CGFloat(cols)
        let keyH = (kbH - padY * 2 - gapY * CGFloat(rows - 1)) / CGFloat(rows)

        for r in 0..<rows {
            if r == 0 {
                // 底部空格键行
                let spaceW = kbW * 0.52
                let spaceRect = CGRect(
                    x: (s - spaceW) / 2,
                    y: kbY + padY,
                    width: spaceW,
                    height: keyH
                )
                ctx.addPath(CGPath(roundedRect: spaceRect, cornerWidth: keyH * 0.28, cornerHeight: keyH * 0.28, transform: nil))
                ctx.fillPath()
            } else {
                for c in 0..<cols {
                    let x = kbX + padX + CGFloat(c) * (keyW + gapX)
                    let y = kbY + padY + CGFloat(r) * (keyH + gapY)
                    let kr = CGRect(x: x, y: y, width: keyW, height: keyH)
                    ctx.addPath(CGPath(roundedRect: kr, cornerWidth: keyH * 0.25, cornerHeight: keyH * 0.25, transform: nil))
                    ctx.fillPath()
                }
            }
        }

        // 上方无线信号弧线
        ctx.setStrokeColor(CGColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.95))
        ctx.setLineCap(.round)
        let center = CGPoint(x: s / 2, y: kbY + kbH + s * 0.02)
        for i in 0..<2 {
            ctx.setLineWidth(s * 0.036)
            let r = s * (0.09 + CGFloat(i) * 0.075)
            ctx.addArc(center: center, radius: r, startAngle: .pi * 0.24, endAngle: .pi * 0.76, clockwise: false)
            ctx.strokePath()
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }
}
