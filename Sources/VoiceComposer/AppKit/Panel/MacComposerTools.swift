#if os(macOS)
  import AppKit

  private typealias Metrics = PanelMetrics

  // MARK: - Tools above the text

  extension ComposerSurface {
    func layoutUtilities(above top: CGFloat, in row: NSRect) {
      let edge = layoutTools(above: top - 6, in: row)
      layoutStatus(above: edge, in: row)
    }

    /// Returns the edge where the status may start.
    private func layoutTools(above bottom: CGFloat, in row: NSRect) -> CGFloat {
      let tools = [buttons.enhance, buttons.restore, buttons.undoEnhancement, buttons.edit]
        .filter { !$0.isHidden }
      let widths = tools.map { tool in
        min(row.width, max(36, tool.intrinsicContentSize.width + 4))
      }

      var cursor = bottom
      for line in Metrics.rows(of: widths, in: row.width, gap: 4).reversed() {
        var leading = row.minX
        cursor -= 34

        for index in line {
          tools[index].frame = NSRect(x: leading, y: cursor, width: widths[index], height: 34)
          leading += widths[index] + 4
        }

        cursor -= 4
      }

      return cursor
    }

    private func layoutStatus(above bottom: CGFloat, in row: NSRect) {
      guard !status.isHidden else {
        return
      }

      status.preferredMaxLayoutWidth = max(1, row.width - 8)
      let height = ceil(status.intrinsicContentSize.height) + 2
      let width = min(row.width, ceil(status.intrinsicContentSize.width) + 8)
      status.frame = NSRect(x: row.minX, y: bottom - height, width: width, height: height)
    }
  }

  // MARK: - Status

  extension NSTextField {
    /// The words alone, drawn by the cell that lays them out.
    func textBitmap() -> InkBitmap? {
      InkBitmap.render(bounds, scale: window?.backingScaleFactor ?? 2) { context in
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        cell?.drawInterior(withFrame: bounds, in: self)
        NSGraphicsContext.restoreGraphicsState()
      }
    }
  }
#endif
