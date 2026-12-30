import SwiftUI
import UIKit
import CoreLocation
import CoreBluetooth
import Combine
import ActivityKit
import GoogleMaps
import GoogleNavigation

var googleKey: String { UserDefaults.standard.string(forKey: "googleKey") ?? "" }

struct Suggestion: Identifiable { let id: String; let title: String; let subtitle: String }

private struct Predictions: Decodable {
    struct Text: Decodable { let text: String }
    struct Format: Decodable { let mainText: Text; let secondaryText: Text? }
    struct Prediction: Decodable { let placeId: String; let structuredFormat: Format }
    struct Item: Decodable { let placePrediction: Prediction? }
    let suggestions: [Item]?
}

@MainActor
final class Nav: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate,
                 @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate,
                 @preconcurrency GMSNavigatorListener, @preconcurrency GMSMapViewDelegate {
    let mapView = GMSMapView(frame: .zero)
    @Published var suggestions: [Suggestion] = []
    private var searchTask: Task<Void, Never>?
    @Published var profile = UserDefaults.standard.integer(forKey:"displayProfile") {
        didSet { UserDefaults.standard.set(profile,forKey:"displayProfile") }
    }
    private var report: Forecast?
    private var chartRequested = false
    private var chartShowing = false
    func testColours() {
        guard !active else { return }
        queuedCard = nil
        chartRequested = true
        chartShowing = true
    }
    private func colourChart() {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        f.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size:CGSize(width:320,height:240),format:f).image { _ in
            UIColor.black.setFill()
            UIRectFill(CGRect(x:0,y:0,width:320,height:240))
            func label(_ s:String,_ x:Int,_ y:Int,_ size:CGFloat) {
                (s as NSString).draw(at:CGPoint(x:CGFloat(x),y:CGFloat(y)),withAttributes:[.font:UIFont.boldSystemFont(ofSize:size),.foregroundColor:UIColor.white])
            }
            label("ZARAA  /  COLOUR CHECK",12,8,18)
            label("01   iPhone JPEG",12,38,13)
            label("02   TFT native",12,122,13)
            let colours:[UIColor] = [.red,.green,.blue,.yellow,.cyan,.white]
            for i in 0..<6 {
                colours[i].setFill()
                for y in [58,144] {
                    UIBezierPath(roundedRect:CGRect(x:CGFloat(12+i*50),y:CGFloat(y),width:46,height:44),cornerRadius:5).fill()
                }
                label(["R","G","B","Y","C","W"][i],29+i*50,194,15)
            }
            label("Compare both rows on the display",12,218,12)
        }
        preview = image
        send(image,chart:true)
    }
    private func drawWeather(at x:CGFloat, y:CGFloat) {
        guard weatherOn else { return }
        let r = CGRect(x:x,y:y,width:72,height:28)
        UIColor(red:0.025,green:0.075,blue:0.14,alpha:1).setFill()
        UIBezierPath(roundedRect:r,cornerRadius:9).fill()
        let c = report?.current.weather_code ?? -1
        var symbol = "cloud"
        if c == 0 { symbol = nightMode ? "moon.fill" : "sun.max.fill" }
        else if c >= 95 { symbol = "cloud.bolt.fill" }
        else if (71...77).contains(c) || (85...86).contains(c) { symbol = "cloud.snow.fill" }
        else if c >= 51 { symbol = "cloud.rain.fill" }
        else if c >= 45 { symbol = "cloud.fog.fill" }
        else if c > 0 { symbol = "cloud.fill" }
        let tint: UIColor = c == 0 ? .yellow : .cyan
        UIImage(systemName:symbol)?.withTintColor(tint,renderingMode:.alwaysOriginal).draw(in:CGRect(x:x+6,y:y+5,width:18,height:18))
        let t = report.map { "\(Int($0.current.temperature_2m.rounded()))°" } ?? "—"
        (t as NSString).draw(at:CGPoint(x:x+28,y:y+4),withAttributes:[.font:UIFont.boldSystemFont(ofSize:16),.foregroundColor:UIColor.white])
    }
    @Published var status = "Ready"
    @Published var linked = false
    @Published var acknowledged = false
    @Published var preview: UIImage?

    private let serviceID = CBUUID(string: "7b1e0001-5c2a-4f6b-9a1d-2f3c4b5a6d7e")
    private let charID = CBUUID(string: "7b1e0002-5c2a-4f6b-9a1d-2f3c4b5a6d7e")
    private let location = CLLocationManager()
    private var central: CBCentralManager!
    private var device: CBPeripheral?
    private var writer: CBCharacteristic?
    private var pending: [Data] = []

    @Published var destination: Place?
    @Published var ready = false
    @Published var garage = Garage.load("garage",as:Garage.self) ?? Garage()
    @Published var ride: Ride?
    @Published var city = "Locating…"
    @Published var weather = ""
    @Published var gps = "Waiting for GPS"
    @Published var errorText = ""
    @Published var linkText = "Scanning"
    @Published var frameBytes = 0
    @Published var cue = Trip.ContentState(arrow:"location.fill",distance:"—",instruction:"Waiting for GPS",footer:"")
    @Published var speedNow = 0
    @Published var progress = 0.0
    @Published var mode = UserDefaults.standard.integer(forKey:"layout") { didSet { UserDefaults.standard.set(mode,forKey:"layout") } }
    @Published var theme = UserDefaults.standard.integer(forKey:"theme") { didSet { UserDefaults.standard.set(theme,forKey:"theme") } }
    @Published var weatherOn = UserDefaults.standard.bool(forKey:"weather") {
        didSet {
            UserDefaults.standard.set(weatherOn,forKey:"weather")
            report = nil
            weather = ""
            lastWeather = .distantPast
            if weatherOn, let l = location.location { updatePlace(l) }
            if !active && linked { card(idleTitle) }
        }
    }
    var active: Bool { ride != nil }
    private var activity: Activity<Trip>?
    private var lastLive = Date.distantPast, lastSave = Date.distantPast, lastWeather = Date.distantPast
    private var cityFix: CLLocation?
    private var requestID = UUID()
    private var lastFrame = Date.distantPast
    private var lastGPS = Date.distantPast
    private var drained = Date.distantPast
    private var waiting = false
    private var wantsBLE = true
    private var idleTitle = "Ready to ride"
    private var queuedCard: String?
    private var stale = false
    private var total = 0.0

    override init() {
        super.init()
        if let draft = Garage.load("draft",as:Ride.self), !garage.rides.contains(where:{$0.id == draft.id}) {
            garage.rides.insert(draft,at:0)
            save()
        }
        for old in Activity<Trip>.activities { Task { await old.end(nil,dismissalPolicy:.immediate) } }
        mapView.delegate = self
        mapView.isMyLocationEnabled = true
        mapView.settings.compassButton = true
        mapView.settings.myLocationButton = true
        location.delegate = self
        location.activityType = .automotiveNavigation
        location.requestWhenInUseAuthorization()
        central = CBCentralManager(delegate:self,queue:nil)
        Timer.scheduledTimer(withTimeInterval:0.32,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    func save() {
        do {
            try Garage.save(garage,key:"garage")
            if !active { try? FileManager.default.removeItem(at:Garage.root.appending(path:"draft")) }
        } catch { errorText = "Could not save ride data. Check iPhone storage." }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways,.authorizedWhenInUse:
            if !active { manager.requestLocation() }
        case .denied,.restricted: city = "Location disabled"; gps = "Allow location in Settings"
        default: break
        }
    }
    func locationManager(_ manager: CLLocationManager,didFailWithError error: Error) {
        gps = "GPS unavailable"
        if !active { city = "Location unavailable" }
    }
    func refresh() {
        guard !active else { return }
        location.requestLocation()
        if destination == nil, let l = location.location {
            mapView.camera = GMSCameraPosition(target: l.coordinate, zoom: 15)
        }
    }
    private func updatePlace(_ l: CLLocation) {
        if cityFix == nil || cityFix!.distance(from:l) > 3000 {
            cityFix = l
            city = String(format:"%.3f, %.3f",l.coordinate.latitude,l.coordinate.longitude)
            Task {
                if let place = try? await CLGeocoder().reverseGeocodeLocation(l).first {
                    city = place.locality ?? place.subLocality ?? place.name ?? city
                }
            }
        }
        guard weatherOn, Date().timeIntervalSince(lastWeather) > 900 else { return }
        lastWeather = Date()
        weather = "Updating…"
        let a = (l.coordinate.latitude*10).rounded()/10
        let b = (l.coordinate.longitude*10).rounded()/10
        Task {
            do {
                let url = URL(string:"https://api.open-meteo.com/v1/forecast?latitude=\(a)&longitude=\(b)&current=temperature_2m,weather_code")!
                let (d,_) = try await URLSession.shared.data(from:url)
                if weatherOn {
                    let fresh = try JSONDecoder().decode(Forecast.self,from:d)
                    report = fresh
                    weather = fresh.title
                    if !active && linked && !chartShowing { card(idleTitle) }
                }
            } catch { report = nil; weather = "Weather unavailable"; lastWeather = Date().addingTimeInterval(-840) }
        }
    }
    // MARK: Search (Places API, New)
    func suggest(_ text: String) {
        searchTask?.cancel()
        guard text.count > 2, coordinate(text) == nil else { suggestions = []; return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            var body: [String: Any] = ["input": text, "regionCode": "in"]
            if let here = location.location?.coordinate {
                body["locationBias"] = ["circle": ["center": ["latitude": here.latitude, "longitude": here.longitude], "radius": 50000.0] as [String: Any]]
            }
            var request = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:autocomplete")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(googleKey, forHTTPHeaderField: "X-Goog-Api-Key")
            request.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, response) = try? await URLSession.shared.data(for: request), !Task.isCancelled else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let found = try? JSONDecoder().decode(Predictions.self, from: data) else {
                errorText = "Google search failed. Check that Places API (New) is enabled for your key."
                return
            }
            suggestions = (found.suggestions ?? []).compactMap { item in
                item.placePrediction.map { Suggestion(id: $0.placeId, title: $0.structuredFormat.mainText.text,
                                                      subtitle: $0.structuredFormat.secondaryText?.text ?? "") }
            }
        }
    }
    // "11.6643, 78.1460"
    func coordinate(_ text: String) -> Place? {
        let n = text.split { ", ".contains($0) }.compactMap { Double($0) }
        guard n.count == 2, abs(n[0]) <= 90, abs(n[1]) <= 180 else { return nil }
        return Place(name: "\(n[0]), \(n[1])", lat: n[0], lon: n[1])
    }

    // MARK: Google navigation
    private func withGoogle(_ action: @escaping @MainActor () -> Void) {
        if mapView.navigator != nil { action(); return }
        Task { @MainActor [weak self] in
            // let the search sheet close before Google shows its terms
            try? await Task.sleep(for: .milliseconds(700))
            let options = GMSNavigationTermsAndConditionsOptions(companyName: "RideNav")
            GMSNavigationServices.showTermsAndConditionsDialogIfNeeded(with: options) { [weak self] accepted in
                Task { @MainActor in
                    guard let self else { return }
                    guard accepted else { self.status = "Accept Google's terms to navigate"; return }
                    self.mapView.isNavigationEnabled = true
                    self.mapView.navigator?.add(self)
                    self.mapView.navigator?.sendsBackgroundNotifications = false
                    action()
                }
            }
        }
    }
    func clearPlan() {
        guard !active else { return }
        requestID = UUID()
        destination = nil
        ready = false
        mapView.navigator?.clearDestinations()
        status = "Ready"
    }
    func plan(_ place: Place) {
        guard !active else { return }
        guard [.authorizedAlways,.authorizedWhenInUse].contains(location.authorizationStatus) else {
            errorText = "Allow location in iPhone Settings to plan routes."
            return
        }
        clearPlan()
        destination = place
        status = "Finding route…"
        let id = requestID
        withGoogle { [weak self] in
            guard let self, id == self.requestID else { return }
            var point: GMSNavigationWaypoint?
            if let placeID = place.placeID {
                point = GMSNavigationWaypoint(placeID: placeID, title: place.name)
            } else if let lat = place.lat, let lon = place.lon {
                point = GMSNavigationWaypoint(location: CLLocationCoordinate2D(latitude: lat, longitude: lon), title: place.name)
            }
            guard let point else { self.status = "Invalid destination"; return }
            self.mapView.travelMode = .twoWheeler
            self.mapView.navigator?.setDestinations([point]) { result in
                Task { @MainActor in
                    guard id == self.requestID else { return }
                    self.ready = result == .OK
                    self.status = self.ready ? "Route ready" : "No route (Google code \(result.rawValue))"
                    if self.ready { self.mapView.cameraMode = .overview }
                }
            }
        }
    }
    func mapView(_ mapView: GMSMapView, didLongPressAt coordinate: CLLocationCoordinate2D) {
        if !active { plan(Place(name: "Dropped pin", lat: coordinate.latitude, lon: coordinate.longitude)) }
    }
    func recenter() { mapView.cameraMode = .following }

    func start(free: Bool = false) {
        guard !active else { return }
        guard [.authorizedAlways,.authorizedWhenInUse].contains(location.authorizationStatus) else {
            errorText = "Allow location access for RideNav in iPhone Settings."
            return
        }
        if free { clearPlan(); status = "Free ride" }
        else {
            guard let dest = destination, ready else { return }
            garage.recent.removeAll { $0.id == dest.id }
            garage.recent.insert(dest,at:0)
            garage.recent = Array(garage.recent.prefix(8))
            save()
            status = "Navigating"
        }
        queuedCard = nil
        lastGPS = .distantPast
        chartRequested = false
        ride = Ride(name:destination?.name ?? "Free ride")
        stale = false
        total = 0
        progress = 0
        speedNow = 0
        cue = .init(arrow:"location.fill",distance:"—",instruction:"Waiting for GPS",footer:status)
        location.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        location.pausesLocationUpdatesAutomatically = false
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()
        location.requestAlwaysAuthorization()
        if !free {
            mapView.navigator?.isGuidanceActive = true
            mapView.cameraMode = .following
        }
        if ActivityAuthorizationInfo().areActivitiesEnabled && !UserDefaults.standard.bool(forKey:"hideLive") {
            do { activity = try Activity.request(attributes:Trip(started:Date()),content:ActivityContent(state:cue,staleDate:Date().addingTimeInterval(30)),pushType:nil) }
            catch { errorText = "Live Activity unavailable. Recording continues." }
        }
    }
    func stop(arrived: Bool = false) {
        guard var completed = ride else { return }
        completed.end = Date()
        garage.rides.insert(completed,at:0)
        ride = nil
        save()
        mapView.navigator?.isGuidanceActive = false
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if let a = activity { Task { await a.end(nil,dismissalPolicy:.immediate) } }
        activity = nil
        clearPlan()
        idleTitle = arrived ? "Arrived" : "Ride saved"
        status = idleTitle
        card(idleTitle)
    }

    // Turn-by-turn data from Google, forwarded to ZARAA
    func navigator(_ navigator: GMSNavigator, didUpdate navInfo: GMSNavigationNavInfo) {
        guard active, destination != nil else { return }
        if navInfo.navState == .rerouting {
            cue = .init(arrow:"arrow.triangle.2.circlepath",distance:"—",instruction:"Rerouting…",footer:cue.footer)
        } else if navInfo.navState == .enroute, let step = navInfo.currentStep {
            let metres = max(0, navInfo.distanceToCurrentStepMeters)
            let remain = max(0, navInfo.distanceToFinalDestinationMeters)
            let seconds = max(0, navInfo.timeToFinalDestinationSeconds)
            total = max(total, remain)
            progress = total > 0 ? min(1, max(0, 1 - remain / total)) : 0
            let eta = Date().addingTimeInterval(seconds).formatted(date:.omitted,time:.shortened)
            cue = .init(arrow: symbol(step.maneuver),
                        distance: metres >= 1000 ? km(metres) : "\(Int(metres)) m",
                        instruction: step.fullInstructionText,
                        footer: "\(km(remain)) · \(Int(ceil(seconds/60))) min · ETA \(eta)")
        }
        updateLive()
    }
    func navigator(_ navigator: GMSNavigator, didArriveAt waypoint: GMSNavigationWaypoint) {
        stop(arrived: true)
    }
    private func symbol(_ m: GMSNavigationManeuver) -> String {
        let n = Int(m.rawValue)
        if (43...62).contains(n) { return n % 2 == 1 ? "arrow.clockwise" : "arrow.counterclockwise" }
        switch m {
        case .destination, .destinationLeft, .destinationRight: return "mappin"
        case .turnRight, .turnSharpRight, .onRampRight, .onRampSharpRight, .offRampRight, .offRampSharpRight:
            return "arrow.turn.up.right"
        case .turnLeft, .turnSharpLeft, .onRampLeft, .onRampSharpLeft, .offRampLeft, .offRampSharpLeft:
            return "arrow.turn.up.left"
        case .turnSlightRight, .turnKeepRight, .forkRight, .mergeRight, .onRampSlightRight, .onRampKeepRight,
             .offRampSlightRight, .offRampKeepRight:
            return "arrow.up.right"
        case .turnSlightLeft, .turnKeepLeft, .forkLeft, .mergeLeft, .onRampSlightLeft, .onRampKeepLeft,
             .offRampSlightLeft, .offRampKeepLeft:
            return "arrow.up.left"
        case .turnUTurnClockwise: return "arrow.uturn.right"
        case .turnUTurnCounterClockwise: return "arrow.uturn.left"
        default: return "arrow.up"
        }
    }

    // MARK: GPS and ride recording
    func locationManager(_ manager: CLLocationManager, didUpdateLocations list: [CLLocation]) {
        guard let here = list.last, here.horizontalAccuracy >= 0 else { return }
        updatePlace(here)
        if !active {
            if destination == nil { mapView.camera = GMSCameraPosition(target: here.coordinate, zoom: 15) }
            return
        }
        guard here.horizontalAccuracy < 50, abs(here.timestamp.timeIntervalSinceNow) < 10 else { return }
        gps = "GPS ±\(Int(here.horizontalAccuracy)) m"
        lastGPS = here.timestamp
        stale = false
        speedNow = Int(max(0,here.speed)*3.6)
        ride?.record(here)
        if let r = ride, Date().timeIntervalSince(lastSave) > 30 {
            lastSave = Date()
            try? Garage.save(r,key:"draft")
        }
        if destination == nil, let r = ride {
            cue = .init(arrow:"location.fill",distance:km(r.metres),instruction:"Free ride",footer:"\(speedNow) km/h · \(clock(Date().timeIntervalSince(r.start)))")
            updateLive()
        }
    }
    private func tick() {
        if active && !stale && Date().timeIntervalSince(lastGPS) >= 10 {
            stale = true
            gps = "Waiting for GPS"
            speedNow = 0
        }
        guard pending.isEmpty, Date().timeIntervalSince(drained) > 0.12 else { return }
        if waiting && Date().timeIntervalSince(drained) < 1.2 { return }
        if chartRequested && !active && linked { chartRequested = false; colourChart(); return }
        if let title = queuedCard { queuedCard = nil; card(title); return }
        guard active, Date().timeIntervalSince(lastFrame) >= 0.8 else { return }
        lastFrame = Date()
        card(nil)
    }
    private func updateLive() {
        guard let a = activity, Date().timeIntervalSince(lastLive) >= 5 else { return }
        lastLive = Date()
        let content = ActivityContent(state:cue,staleDate:Date().addingTimeInterval(30))
        Task { await a.update(content) }
    }
    private var nightMode: Bool {
        let hour = Calendar.current.component(.hour,from:Date())
        return theme == 2 || (theme == 0 && (hour >= 18 || hour < 6))
    }
    func card(_ title: String?) {
        chartShowing = false
        if !pending.isEmpty || Date().timeIntervalSince(drained) < 0.12 || (waiting && Date().timeIntervalSince(drained) < 1.2) {
            queuedCard = title
            return
        }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let image = UIGraphicsImageRenderer(size:CGSize(width:320,height:240),format:f).image { _ in
            let ink: UIColor = nightMode ? .white : .black
            (nightMode ? UIColor.black : UIColor.white).setFill()
            UIRectFill(CGRect(x:0,y:0,width:320,height:240))
            func label(_ s:String,_ y:CGFloat,_ size:CGFloat,_ color:UIColor) {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                style.lineBreakMode = .byTruncatingTail
                (s as NSString).draw(in:CGRect(x:5,y:y,width:310,height:size*1.4),withAttributes:[.font:UIFont.boldSystemFont(ofSize:size),.foregroundColor:color,.paragraphStyle:style])
            }
            drawWeather(at:241,y:7)
            if active && destination != nil { label("Google Maps",227,9,.gray) }
            if let title {
                label("Z A R A A",67,30,.systemBlue)
                label(title,124,23,ink)
            } else {
                UIImage(systemName:cue.arrow)?.withTintColor(.systemBlue,renderingMode:.alwaysOriginal).draw(in:CGRect(x:125,y:10,width:70,height:70))
                label(cue.distance,80,38,ink)
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                (cue.instruction as NSString).draw(with:CGRect(x:8,y:128,width:304,height:46),options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:[.font:UIFont.boldSystemFont(ofSize:18),.foregroundColor:ink,.paragraphStyle:style],context:nil)
                label(stale ? "Waiting for GPS" : "\(speedNow) km/h",178,20,.systemBlue)
                if mode != 2 { label(cue.footer,208,15,ink) }
            }
        }
        preview = image
        send(image)
    }
    // MARK: Bluetooth
    private func send(_ image: UIImage, chart: Bool = false) {
        guard let device, writer != nil, pending.isEmpty else { return }
        var bytes: Data?
        for q: CGFloat in [0.6,0.45,0.32,0.2,0.1] {
            if let data = image.jpegData(compressionQuality:q), data.count <= 30000 {
                bytes = data
                break
            }
        }
        guard let jpg = bytes else { frameBytes = 0; return }
        frameBytes = jpg.count
        waiting = acknowledged
        let size = device.maximumWriteValueLength(for: .withoutResponse) - 1
        guard size > 0 else { return }
        pending = [Data([4,UInt8(clamping:profile)]),Data([5,chart ? 1 : 0]),Data([1, UInt8(jpg.count & 255), UInt8(jpg.count >> 8)])]
        for start in stride(from: 0, to: jpg.count, by: size) {
            pending.append(Data([2]) + jpg.subdata(in: start..<min(start + size, jpg.count)))
        }
        pump()
    }
    private func pump() {
        guard let device, let writer else { return }
        while !pending.isEmpty && device.canSendWriteWithoutResponse {
            device.writeValue(pending.removeFirst(), for: writer, type: .withoutResponse)
        }
        if pending.isEmpty { drained = Date() }
    }
    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { pump() }
    func peripheral(_ p: CBPeripheral,didUpdateValueFor c: CBCharacteristic,error: Error?) {
        switch c.value?.first {
        case 3: acknowledged = true; waiting = false
        default: break
        }
    }
    func connect(_ on: Bool) {
        wantsBLE = on
        if !on {
            central.stopScan()
            if let device { central.cancelPeripheralConnection(device) }
            linkText = "Disconnected"
        } else { centralManagerDidUpdateState(central) }
    }
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn {
            if wantsBLE && !linked {
                linkText = "Scanning"
                c.scanForPeripherals(withServices:[serviceID])
            }
        } else {
            resetLink()
            linkText = "Bluetooth unavailable"
        }
    }
    private func resetLink() {
        device = nil
        linked = false
        writer = nil
        pending = []
        waiting = false
        acknowledged = false
        queuedCard = nil
        chartShowing = false
        chartRequested = false
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        guard wantsBLE else { return }
        device = p
        c.stopScan()
        c.connect(p)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.delegate = self
        p.discoverServices([serviceID])
    }
    func centralManager(_ c: CBCentralManager,didFailToConnect p: CBPeripheral,error: Error?) {
        resetLink()
        centralManagerDidUpdateState(c)
    }
    func centralManager(_ c: CBCentralManager,didDisconnectPeripheral p: CBPeripheral,error: Error?) {
        resetLink()
        if wantsBLE { centralManagerDidUpdateState(c) }
    }
    func peripheral(_ p: CBPeripheral,didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where:{$0.uuid == serviceID}) else { central.cancelPeripheralConnection(p); return }
        p.discoverCharacteristics([charID],for:s)
    }
    func peripheral(_ p: CBPeripheral,didDiscoverCharacteristicsFor s: CBService,error: Error?) {
        guard let w = s.characteristics?.first(where:{$0.uuid == charID}) else { central.cancelPeripheralConnection(p); return }
        writer = w
        linked = true
        linkText = "Connected"
        p.setNotifyValue(true,for:w)
        if !active { queuedCard = idleTitle }
    }
}
