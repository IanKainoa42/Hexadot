import SwiftUI

struct HexBoardView: View {
    let store: GameStore
    let parallaxOffset: CGSize

    var body: some View {
        GeometryReader { geometry in
            let layout = HexBoardLayout(coordinates: store.coordinates, size: geometry.size)
            TimelineView(.animation(paused: store.flights.isEmpty)) { timeline in
                Canvas { context, size in
                    drawBoard(context: &context, size: size, layout: layout, now: timeline.date)
                }
            }
            .accessibilityElement(children: .contain)
            .overlay {
                ForEach(store.cells.indices, id: \.self) { index in
                    if !store.cells[index].isVoid {
                        Button {
                            store.tapCell(index)
                        } label: {
                            Color.clear
                                .contentShape(HexagonShape())
                        }
                        .buttonStyle(.plain)
                        .frame(width: layout.radius * 1.5, height: layout.radius * 1.5)
                        .position(layout.centers[index])
                            .accessibilityLabel(accessibilityLabel(for: index))
                            .accessibilityIdentifier("hex-\(index)")
                            .accessibilityValue(store.hintIndex == index ? "hinted" : "")
                    }
                }
            }
        }
        .aspectRatio(HexBoardLayout.aspectRatio(for: store.coordinates), contentMode: .fit)
        .background(AppTheme.board, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(store.isGameOver ? AppTheme.muted.opacity(0.4) : store.currentTheme.color.opacity(0.55))
        }
        .shadow(color: store.isGameOver ? .clear : store.currentTheme.color.opacity(0.25), radius: 24)
    }

    private func drawBoard(context: inout GraphicsContext, size: CGSize, layout: HexBoardLayout, now: Date) {
        for index in store.cells.indices {
            var cellContext = context
            drawCell(index, context: &cellContext, layout: layout)
        }
        for flight in store.flights {
            guard layout.centers.indices.contains(flight.source), layout.centers.indices.contains(flight.destination) else { continue }
            let source = layout.centers[flight.source]
            let target = layout.centers[flight.destination]
            let elapsed = now.timeIntervalSince(flight.startedAt)
            let linear = max(0, min(1, flight.duration > 0 ? elapsed / flight.duration : 1))
            // easeInOut, matching the feel of the old withAnimation curve
            let eased = linear < 0.5 ? 2 * linear * linear : 1 - pow(-2 * linear + 2, 2) / 2
            let progress = eased * flight.targetFraction
            let dx = target.x - source.x
            let dy = target.y - source.y
            let length = (dx * dx + dy * dy).squareRoot()
            // A very slight bow off the straight line — peaks mid-flight, gone at both ends.
            let bow = length > 0 ? sin(linear * .pi) * layout.radius * 0.12 : 0
            let perpX = length > 0 ? -dy / length : 0
            let perpY = length > 0 ? dx / length : 0
            let point = CGPoint(
                x: source.x + dx * progress + perpX * bow,
                y: source.y + dy * progress + perpY * bow
            )
            let color = PlayerTheme.all[flight.owner].color
            let radius = max(3, layout.radius * 0.12)
            var flightContext = context
            flightContext.addFilter(.shadow(color: color, radius: radius * 1.8))
            flightContext.fill(
                Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(color)
            )
        }
    }

    private func drawCell(_ index: Int, context: inout GraphicsContext, layout: HexBoardLayout) {
        let cell = store.cells[index]
        let center = layout.centers[index]
        let isExploding = store.exploding.contains(index)
        let radius = layout.radius * (isExploding ? 1.06 : 0.92)
        let path = HexBoardLayout.hexPath(center: center, radius: radius)

        if cell.isVoid {
            context.fill(path, with: .color(AppTheme.void))
            return
        }

        if isExploding, let owner = cell.owner {
            // Chromatic-split bloom: three colour-fringed glows, nudged apart and blended
            // additively, read as a holographic flare rather than one flat-colour shadow.
            let ownerColor = PlayerTheme.all[owner].color
            let fringes: [(CGPoint, Color)] = [
                (CGPoint(x: -layout.radius * 0.06, y: 0), Color(red: 1, green: 0.25, blue: 0.4)),
                (CGPoint(x: layout.radius * 0.06, y: 0), Color(red: 0.3, green: 0.85, blue: 1)),
                (.zero, ownerColor)
            ]
            var burstContext = context
            burstContext.blendMode = .plusLighter
            for (offset, fringeColor) in fringes {
                var fringeContext = burstContext
                fringeContext.translateBy(x: offset.x, y: offset.y)
                fringeContext.addFilter(.shadow(color: fringeColor, radius: layout.radius * 0.35))
                fringeContext.stroke(path, with: .color(fringeColor.opacity(0.55)), lineWidth: max(1, layout.radius * 0.05))
            }
        }

        if cell.wallTurns > 0 {
            context.fill(path, with: .color(Color(red: 0.19, green: 0.21, blue: 0.37)))
            context.stroke(path, with: .color(Color(red: 0.79, green: 0.71, blue: 1).opacity(0.85)), lineWidth: max(1.5, layout.radius * 0.07))
            drawText("▦\(cell.wallTurns)", at: center, color: .white, size: layout.radius * 0.4, context: &context)
            return
        }

        context.fill(path, with: .color(AppTheme.cell))
        context.stroke(path, with: .color(Color.white.opacity(0.07)), lineWidth: 1)

        if let owner = cell.owner, cell.count > 0 {
            let ownerColor = PlayerTheme.all[owner].color
            if store.isCountHidden(index) {
                // Fixed mid opacity, no pips, no critical glow. Masking only the pips
                // would still leak the count through the fill and the glow, which is
                // what made Turn Memory pointless. The "?" keeps ownership legible.
                context.fill(path, with: .color(ownerColor.opacity(0.26)))
                drawText("?", at: center, color: ownerColor.opacity(0.85), size: layout.radius * 0.52, context: &context)
            } else {
                let mass = CascadeEngine.criticalMass(cells: store.cells, adjacency: store.adjacency, index: index)
                let fraction = min(1, Double(cell.count) / Double(max(1, mass)))
                context.fill(path, with: .color(ownerColor.opacity(0.13 + fraction * 0.27)))
                if store.isNearCritical(index) {
                    context.addFilter(.shadow(color: ownerColor, radius: layout.radius * 0.22))
                    context.stroke(path, with: .color(ownerColor.opacity(0.9)), lineWidth: max(1.5, layout.radius * 0.055))
                }
                drawPips(count: cell.count, center: center, radius: layout.radius, color: ownerColor, context: &context)
            }
        }

        if cell.cracks > 0 {
            let crackColor = Color.white.opacity(0.16 + Double(cell.cracks) * 0.08)
            for crack in 0..<min(cell.cracks, 3) {
                let angle = Double(crack) * .pi * 0.66 - .pi * 0.35
                var crackPath = Path()
                crackPath.move(to: center)
                crackPath.addLine(to: CGPoint(
                    x: center.x + cos(angle) * layout.radius * 0.56,
                    y: center.y + sin(angle) * layout.radius * 0.56
                ))
                context.stroke(crackPath, with: .color(crackColor), lineWidth: 1)
            }
        }

        if cell.frozenTurns > 0 {
            context.fill(path, with: .color(Color.cyan.opacity(0.12)))
            context.stroke(path, with: .color(Color(red: 0.63, green: 0.90, blue: 1)), lineWidth: max(2, layout.radius * 0.09))
            drawText("❄\(cell.frozenTurns)", at: CGPoint(x: center.x, y: center.y - layout.radius * 0.48), color: .white, size: layout.radius * 0.26, context: &context)
        }

        if store.hintIndex == index {
            context.addFilter(.shadow(color: Color(red: 1, green: 0.84, blue: 0.42), radius: layout.radius * 0.25))
            context.stroke(path, with: .color(Color(red: 1, green: 0.84, blue: 0.42)), style: StrokeStyle(lineWidth: max(2, layout.radius * 0.07), dash: [5, 4]))
        }

        if let feedback = store.feedback[index] {
            let feedbackColor: Color = switch feedback {
            case .captured: .white
            case .blocked: Color(red: 0.48, green: 0.65, blue: 0.80)
            case .absorbed: Color(red: 0.78, green: 0.94, blue: 1)
            case .invalid: Color(red: 0.98, green: 0.44, blue: 0.52)
            }
            context.stroke(path, with: .color(feedbackColor), lineWidth: max(2, layout.radius * 0.1))
        }
    }

    private func drawPips(count: Int, center: CGPoint, radius: CGFloat, color: Color, context: inout GraphicsContext) {
        if count > 12 {
            drawText(
                String(count),
                at: CGPoint(x: center.x + parallaxOffset.width, y: center.y + parallaxOffset.height),
                color: color,
                size: radius * 0.62,
                context: &context
            )
            return
        }
        let pipRadius = max(2, radius * (count <= 3 ? 0.11 : 0.085))
        let columns = count <= 3 ? count : min(4, Int(ceil(sqrt(Double(count)))))
        let rows = Int(ceil(Double(count) / Double(columns)))
        let spacing = pipRadius * 2.55
        for pip in 0..<count {
            let row = pip / columns
            let column = pip % columns
            let countInRow = min(columns, count - row * columns)
            let x = center.x + (CGFloat(column) - CGFloat(countInRow - 1) / 2) * spacing + parallaxOffset.width
            let y = center.y + (CGFloat(row) - CGFloat(rows - 1) / 2) * spacing + parallaxOffset.height
            var pipContext = context
            pipContext.addFilter(.shadow(color: color, radius: pipRadius))
            pipContext.fill(
                Path(ellipseIn: CGRect(x: x - pipRadius, y: y - pipRadius, width: pipRadius * 2, height: pipRadius * 2)),
                with: .color(color)
            )
        }
    }

    private func drawText(_ text: String, at point: CGPoint, color: Color, size: CGFloat, context: inout GraphicsContext) {
        context.draw(
            Text(text).font(.system(size: max(8, size), weight: .bold)).foregroundStyle(color),
            at: point,
            anchor: .center
        )
    }

    private func accessibilityLabel(for index: Int) -> String {
        let cell = store.cells[index]
        if cell.wallTurns > 0 { return "Wall, \(cell.wallTurns) turns remaining" }
        guard let owner = cell.owner, cell.count > 0 else { return "Empty hex" }
        let suffix = cell.count == 1 ? "" : "s"
        return "\(PlayerTheme.all[owner].name), \(cell.count) orb\(suffix)"
    }
}

/// Flat-top cell geometry, in units of the hex circumradius.
///
/// Cells are flat-top (a vertex points left and right), which makes the *board* — itself a
/// hexagon of hexagons — stand on vertical sides and read taller than it is wide. That is the
/// shape a portrait phone has room for: at the same board width a flat-top layout buys a hex
/// ~10% larger than the pointy-top one it replaced, because the horizontal column pitch drops
/// from √3 to 1.5. Rotation is purely presentational — adjacency is axial and untouched.
private let hexCellWidth: CGFloat = 2
private let hexCellHeight: CGFloat = sqrt(3)

private struct HexBoardLayout {
    let centers: [CGPoint]
    let radius: CGFloat

    init(coordinates: [AxialCoordinate], size: CGSize) {
        guard !coordinates.isEmpty else {
            centers = []
            radius = 1
            return
        }
        let raw = coordinates.map(HexBoardLayout.rawPoint)
        let minX = raw.map(\.x).min() ?? 0
        let maxX = raw.map(\.x).max() ?? 0
        let minY = raw.map(\.y).min() ?? 0
        let maxY = raw.map(\.y).max() ?? 0
        let spanX = maxX - minX + hexCellWidth
        let spanY = maxY - minY + hexCellHeight
        let available = CGSize(width: max(1, size.width - 16), height: max(1, size.height - 16))
        let computedRadius = max(3, min(available.width / spanX, available.height / spanY))
        radius = computedRadius
        let contentWidth = spanX * computedRadius
        let contentHeight = spanY * computedRadius
        let offsetX = (size.width - contentWidth) / 2 + hexCellWidth * computedRadius / 2
        let offsetY = (size.height - contentHeight) / 2 + hexCellHeight * computedRadius / 2
        centers = raw.map { point in
            CGPoint(x: (point.x - minX) * computedRadius + offsetX, y: (point.y - minY) * computedRadius + offsetY)
        }
    }

    /// Axial coordinate → unit-circumradius offset. The single source of the layout's
    /// geometry: `init` and `aspectRatio(for:)` both run this same span math, one inside the
    /// GeometryReader and one outside it, and a disagreement would sit the board off-centre.
    static func rawPoint(_ coordinate: AxialCoordinate) -> CGPoint {
        CGPoint(
            x: 1.5 * CGFloat(coordinate.q),
            y: sqrt(3) * (CGFloat(coordinate.r) + CGFloat(coordinate.q) / 2)
        )
    }

    static func aspectRatio(for coordinates: [AxialCoordinate]) -> CGFloat {
        guard !coordinates.isEmpty else { return 1 }
        let raw = coordinates.map(rawPoint)
        let width = (raw.map(\.x).max() ?? 0) - (raw.map(\.x).min() ?? 0) + hexCellWidth
        let height = (raw.map(\.y).max() ?? 0) - (raw.map(\.y).min() ?? 0) + hexCellHeight
        return width / height
    }

    static func hexPath(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        for corner in 0..<6 {
            // No -90° phase: the first vertex sits at 0°, pointing right, so the hex has flat
            // top and bottom edges and the board it tiles stands on vertical sides.
            let angle = Double(corner) * 60 * .pi / 180
            let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            corner == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

private struct HexagonShape: Shape {
    func path(in rect: CGRect) -> Path {
        HexBoardLayout.hexPath(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2)
    }
}
