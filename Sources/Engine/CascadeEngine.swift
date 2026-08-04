import Foundation

enum CascadeEngine {
    static let directions = [
        AxialCoordinate(q: 1, r: 0),
        AxialCoordinate(q: 1, r: -1),
        AxialCoordinate(q: 0, r: -1),
        AxialCoordinate(q: -1, r: 0),
        AxialCoordinate(q: -1, r: 1),
        AxialCoordinate(q: 0, r: 1)
    ]

    static func coordinates(radius: Int) -> [AxialCoordinate] {
        var result: [AxialCoordinate] = []
        for q in -radius...radius {
            for r in -radius...radius where max(abs(q), abs(r), abs(q + r)) <= radius {
                result.append(AxialCoordinate(q: q, r: r))
            }
        }
        return result
    }

    static func adjacency(for coordinates: [AxialCoordinate]) -> [[Int]] {
        let index = Dictionary(uniqueKeysWithValues: coordinates.enumerated().map { ($0.element, $0.offset) })
        return coordinates.map { coordinate in
            directions.compactMap { direction in
                index[AxialCoordinate(q: coordinate.q + direction.q, r: coordinate.r + direction.r)]
            }
        }
    }

    static func criticalMass(cells: [CascadeCell], adjacency: [[Int]], index: Int) -> Int {
        max(1, adjacency[index].count { !cells[$0].isVoid })
    }

    static func explodingCells(cells: [CascadeCell], adjacency: [[Int]]) -> [Int] {
        cells.indices.filter { index in
            let cell = cells[index]
            return !cell.isVoid && cell.frozenTurns == 0 && cell.wallTurns == 0 &&
                cell.count >= criticalMass(cells: cells, adjacency: adjacency, index: index)
        }
    }

    static func distinctOwners(in cells: [CascadeCell]) -> Set<Int> {
        Set(cells.compactMap { $0.count > 0 ? $0.owner : nil })
    }

    @discardableResult
    static func applyWave(
        cells: inout [CascadeCell],
        adjacency: [[Int]],
        crackLimit: Int,
        exploding: [Int]
    ) -> Int {
        var incoming: [Int: [Int: Int]] = [:]

        for index in exploding {
            let owner = cells[index].owner
            let mass = criticalMass(cells: cells, adjacency: adjacency, index: index)
            cells[index].count -= mass
            cells[index].cracks += 1
            if cells[index].count <= 0 {
                cells[index].count = 0
                cells[index].owner = nil
            }
            guard let owner else { continue }
            for neighbor in adjacency[index] where !cells[neighbor].isVoid {
                incoming[neighbor, default: [:]][owner, default: 0] += 1
            }
        }

        var collapses = 0
        for index in exploding where !cells[index].isVoid && cells[index].cracks >= crackLimit {
            cells[index] = CascadeCell(owner: nil, isVoid: true)
            collapses += 1
        }

        for (index, forces) in incoming.sorted(by: { $0.key < $1.key }) {
            guard !cells[index].isVoid, cells[index].wallTurns == 0 else { continue }
            if cells[index].frozenTurns > 0 {
                cells[index].count += forces.values.reduce(0, +)
                continue
            }

            let winner = forces.sorted { lhs, rhs in
                lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
            }.first
            cells[index].count += forces.values.reduce(0, +)
            cells[index].owner = winner?.key
        }
        return collapses
    }

    static func resolve(
        cells: inout [CascadeCell],
        adjacency: [[Int]],
        crackLimit: Int,
        guardLimit: Int = 200_000
    ) -> WaveResult {
        var result = WaveResult()
        var iteration = 0
        while iteration < guardLimit {
            iteration += 1
            if distinctOwners(in: cells).count <= 1 { break }
            let exploding = explodingCells(cells: cells, adjacency: adjacency)
            if exploding.isEmpty { break }
            result.chain += exploding.count
            result.collapses += applyWave(
                cells: &cells,
                adjacency: adjacency,
                crackLimit: crackLimit,
                exploding: exploding
            )
        }
        return result
    }
}
