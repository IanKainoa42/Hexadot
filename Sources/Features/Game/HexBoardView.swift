import SwiftUI

struct HexBoardView: View {
    let store: GameStore
    let parallaxOffset: CGSize

    var body: some View {
        GeometryReader { geometry in
            let layout = HexBoardLayout(coordinates: store.coordinates, size: geometry.size)
            Canvas { context, size in
                drawBoard(context: &context, size: size, layout: layout)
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

    private func drawBoard(context: inout GraphicsContext, size: CGSize, layout: HexBoardLayout) {
        for index in store.cells.indices {
            var cellContext = context
            drawCell(index, context: &cellContext, layout: layout)
        }
        for flight in store.flights {
            guard layout.centers.indices.contains(flight.source), layout.centers.indices.contains(flight.destination) else { continue }
            let source = layout.centers[flight.source]
            let target = layout.centers[flight.destination]
            let progress = flight.progress * flight.targetFraction
            let point = CGPoint(
                x: source.x + (target.x - source.x) * progress,
                y: source.y + (target.y - source.y) * progress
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
            context.addFilter(.shadow(color: PlayerTheme.all[owner].color, radius: layout.radius * 0.35))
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
            let mass = CascadeEngine.criticalMass(cells: store.cells, adjacency: store.adjacency, index: index)
            let fraction = min(1, Double(cell.count) / Double(max(1, mass)))
            context.fill(path, with: .color(ownerColor.opacity(0.13 + fraction * 0.27)))
            if store.isNearCritical(index) {
                context.addFilter(.shadow(color: ownerColor, radius: layout.radius * 0.22))
                context.stroke(path, with: .color(ownerColor.opacity(0.9)), lineWidth: max(1.5, layout.radius * 0.055))
            }
            drawPips(count: cell.count, center: center, radius: layout.radius, color: ownerColor, context: &context)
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
            let pipCenter = CGPoint(x: x, y: y)
            let pipPath = Path(ellipseIn: CGRect(x: x - pipRadius, y: y - pipRadius, width: pipRadius * 2, height: pipRadius * 2))
            var pipContext = context
            pipContext.addFilter(.shadow(color: color.opacity(0.9), radius: pipRadius * 1.15))
            pipContext.fill(
                pipPath,
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(0.72), location: 0),
                        .init(color: color, location: 0.28),
                        .init(color: color.opacity(0.82), location: 0.68),
                        .init(color: Color.black.opacity(0.48), location: 1)
                    ]),
                    center: CGPoint(
                        x: pipCenter.x - pipRadius * 0.32 - parallaxOffset.width * 0.12,
                        y: pipCenter.y - pipRadius * 0.38 - parallaxOffset.height * 0.12
                    ),
                    startRadius: 0,
                    endRadius: pipRadius * 1.34
                )
            )
            let highlightRadius = max(0.8, pipRadius * 0.18)
            pipContext.fill(
                Path(ellipseIn: CGRect(
                    x: pipCenter.x - pipRadius * 0.48 - highlightRadius,
                    y: pipCenter.y - pipRadius * 0.50 - highlightRadius,
                    width: highlightRadius * 2,
                    height: highlightRadius * 2
                )),
                with: .color(Color.white.opacity(0.46))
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

private struct HexBoardLayout {
    let centers: [CGPoint]
    let radius: CGFloat

    init(coordinates: [AxialCoordinate], size: CGSize) {
        guard !coordinates.isEmpty else {
            centers = []
            radius = 1
            return
        }
        let raw = coordinates.map { coordinate in
            CGPoint(
                x: sqrt(3) * (CGFloat(coordinate.q) + CGFloat(coordinate.r) / 2),
                y: 1.5 * CGFloat(coordinate.r)
            )
        }
        let minX = raw.map(\.x).min() ?? 0
        let maxX = raw.map(\.x).max() ?? 0
        let minY = raw.map(\.y).min() ?? 0
        let maxY = raw.map(\.y).max() ?? 0
        let spanX = maxX - minX + sqrt(3)
        let spanY = maxY - minY + 2
        let available = CGSize(width: max(1, size.width - 16), height: max(1, size.height - 16))
        let computedRadius = max(3, min(available.width / spanX, available.height / spanY))
        radius = computedRadius
        let contentWidth = spanX * computedRadius
        let contentHeight = spanY * computedRadius
        let offsetX = (size.width - contentWidth) / 2 + sqrt(3) * computedRadius / 2
        let offsetY = (size.height - contentHeight) / 2 + computedRadius
        centers = raw.map { point in
            CGPoint(x: (point.x - minX) * computedRadius + offsetX, y: (point.y - minY) * computedRadius + offsetY)
        }
    }

    static func aspectRatio(for coordinates: [AxialCoordinate]) -> CGFloat {
        guard !coordinates.isEmpty else { return 1 }
        let rawX = coordinates.map { sqrt(3) * (CGFloat($0.q) + CGFloat($0.r) / 2) }
        let rawY = coordinates.map { 1.5 * CGFloat($0.r) }
        let width = (rawX.max() ?? 0) - (rawX.min() ?? 0) + sqrt(3)
        let height = (rawY.max() ?? 0) - (rawY.min() ?? 0) + 2
        return width / height
    }

    static func hexPath(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        for corner in 0..<6 {
            let angle = (Double(corner) * 60 - 90) * .pi / 180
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
