import Foundation
import CoreLocation

struct Station: Codable, Identifiable {
    var name: String
    var lat: Double
    var lon: Double
    var lines: [String]
    var id: String { name }
}

struct Leg: Codable, Identifiable {
    var line: String
    var stations: [String]
    var id: String { line + (stations.first ?? "") }
}

struct Journey: Codable {
    var origin: String
    var destination: String
    var startMinute: Int
    var endMinute: Int
    var enabled: Bool
    var legs: [Leg]
    func isActive(_ date: Date = Date()) -> Bool {
        guard enabled else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if startMinute == endMinute { return true }
        return startMinute < endMinute ? m >= startMinute && m < endMinute : m >= startMinute || m < endMinute
    }
}

func stationName(_ input: String) -> String {
    let s = input.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "(")[0]
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let result = s.hasSuffix("역") ? String(s.dropLast()) : s
    return result == "총신대입구" ? "이수" : result
}

final class RailCatalog {
    let stations: [Station]
    let graph: [String: [String: Set<String>]]
    var searchable: [String] { Array(Set(graph.values.flatMap { $0.keys })).sorted() }

    init(stations: [Station], edges: [String: [[String]]]) {
        self.stations = stations
        var g: [String: [String: Set<String>]] = [:]
        let loop = ["응암", "역촌", "불광", "독바위", "연신내", "구산", "응암"]
        for (line, pairs) in edges {
            for pair in pairs where pair.count == 2 {
                let a = stationName(pair[0]), b = stationName(pair[1])
                if line == "6호선", let n = (0..<(loop.count - 1)).first(where: {
                    (loop[$0] == a && loop[$0 + 1] == b) || (loop[$0] == b && loop[$0 + 1] == a)
                }) {
                    g[line, default: [:]][loop[n], default: []].insert(loop[n + 1])
                    if g[line]?[loop[n + 1]] == nil { g[line, default: [:]][loop[n + 1]] = [] }
                } else {
                    g[line, default: [:]][a, default: []].insert(b)
                    g[line, default: [:]][b, default: []].insert(a)
                }
            }
        }
        graph = g
    }

    static func load() throws -> RailCatalog {
        guard let stationsURL = Bundle.main.url(forResource: "stations", withExtension: "json"),
              let edgesURL = Bundle.main.url(forResource: "edges", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let decoder = JSONDecoder()
        return try RailCatalog(stations: decoder.decode([Station].self, from: Data(contentsOf: stationsURL)),
                               edges: decoder.decode([String: [[String]]].self, from: Data(contentsOf: edgesURL)))
    }

    func location(_ name: String, line: String) -> CLLocation? {
        guard let s = stations.first(where: { stationName($0.name) == stationName(name) && $0.lines.contains(line) }) else { return nil }
        return CLLocation(latitude: s.lat, longitude: s.lon)
    }

    func steps(line: String, from: String, to: String) -> Int? {
        let source = stationName(from), target = stationName(to)
        if source == target { return 0 }
        guard let edges = graph[line], edges[source] != nil else { return nil }
        var queue: [(String, Int)] = [(source, 0)]
        var visited: Set<String> = [source]
        var offset = 0
        while offset < queue.count {
            let (node, distance) = queue[offset]; offset += 1
            for neighbor in edges[node] ?? [] where !visited.contains(neighbor) {
                if neighbor == target { return distance + 1 }
                visited.insert(neighbor); queue.append((neighbor, distance + 1))
            }
        }
        return nil
    }

    func route(_ origin: String, _ destination: String) -> [Leg]? {
        struct Node: Hashable { let station: String; let line: String }
        let start = stationName(origin), goal = stationName(destination)
        guard start != goal else { return nil }
        var linesAt: [String: [String]] = [:]
        for (line, stations) in graph where (1...9).contains(where: { line == "\($0)호선" }) {
            for station in stations.keys { linesAt[station, default: []].append(line) }
        }
        var best: [Node: Int] = [:], previous: [Node: Node] = [:]
        var queue: [(Node, Int)] = []
        for line in linesAt[start, default: []].sorted() {
            let n = Node(station: start, line: line); best[n] = 0; queue.append((n, 0))
        }
        var finish: Node?
        while !queue.isEmpty {
            queue.sort { $0.1 < $1.1 }
            let (n, cost) = queue.removeFirst()
            guard best[n] == cost else { continue }
            if n.station == goal { finish = n; break }
            let neighbors = (graph[n.line]?[n.station] ?? []).sorted().map { (Node(station: $0, line: n.line), 1) }
                + linesAt[n.station, default: []].filter { $0 != n.line }.sorted().map { (Node(station: n.station, line: $0), 1000) }
            for (next, added) in neighbors where cost + added < best[next, default: Int.max] {
                best[next] = cost + added; previous[next] = n; queue.append((next, cost + added))
            }
        }
        guard var cursor = finish else { return nil }
        var nodes = [cursor]
        while let p = previous[cursor] { nodes.append(p); cursor = p }
        let path = nodes.reversed()
        var legs: [Leg] = []
        for n in path {
            if legs.last?.line != n.line { legs.append(Leg(line: n.line, stations: [n.station])) }
            else if legs[legs.count - 1].stations.last != n.station { legs[legs.count - 1].stations.append(n.station) }
        }
        return legs.filter { $0.stations.count > 1 }
    }
}
