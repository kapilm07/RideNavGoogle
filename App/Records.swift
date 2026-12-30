import CoreLocation
import Foundation
struct Place: Codable, Identifiable {
    let name: String
    var placeID: String? = nil
    var lat: Double? = nil
    var lon: Double? = nil
    var id: String { placeID ?? "\(lat ?? 0),\(lon ?? 0)" }
}
struct Sample: Codable {
    let lat, lon, speed: Double
    let date: Date
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}
struct Ride: Codable, Identifiable {
    var id = UUID()
    var name: String
    var start = Date()
    var end = Date()
    var points = [Sample]()
    var metres = 0.0
    var moving = 0.0
    var peak = 0.0
    var duration: Double { max(0,end.timeIntervalSince(start)) }
    var average: Double { metres * 3.6 / max(1,duration) }
    mutating func record(_ loc: CLLocation) {
        guard loc.horizontalAccuracy <= 30, loc.timestamp >= start else { return }
        let speed = max(0,loc.speed)
        if let p = points.last {
            let dt = loc.timestamp.timeIntervalSince(p.date)
            guard dt >= 1 else { return }
            let d = loc.distance(from: CLLocation(latitude: p.lat, longitude: p.lon))
            if dt < 15 {
                guard d / dt < 75 else { return }
                if speed < 0.9 || d < 2 { return }
                metres += d
                moving += dt
            }
        }
        peak = max(peak, speed * 3.6)
        end = loc.timestamp
        points.append(Sample(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, speed: speed*3.6,date: end))
    }
}
struct Garage: Codable {
    var recent = [Place]()
    var favourites = [Place]()
    var slots = [String:Place]()
    var rides = [Ride]()
    static let root = URL.applicationSupportDirectory.appending(path: "RideNav")
    static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        guard let data = try? Data(contentsOf: root.appending(path:key)) else { return nil }
        return try? JSONDecoder().decode(type, from:data)
    }
    static func save<T: Encodable>(_ value: T, key: String) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories:true)
        try JSONEncoder().encode(value).write(to:root.appending(path:key),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
}
func km(_ metres: Double) -> String { String(format:"%.1f km",metres/1000) }
func clock(_ seconds: Double) -> String {
    let n = max(0,Int(seconds))
    return String(format:"%d:%02d:%02d", n/3600,n/60%60,n%60)
}
struct Forecast: Decodable {
    struct Current: Decodable { let temperature_2m: Double; let weather_code: Int }
    let current: Current
    var title: String {
        let c = current.weather_code
        let sky = c == 0 ? "Clear" : c <= 3 ? "Cloudy" : c <= 48 ? "Fog" : c >= 95 ? "Storm" : (71...77).contains(c) ? "Snow" : "Rain"
        return "\(Int(current.temperature_2m.rounded()))°C · \(sky)"
    }
}
