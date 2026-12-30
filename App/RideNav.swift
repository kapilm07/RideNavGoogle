import SwiftUI
import GoogleMaps
import GoogleNavigation
import Charts

@main
struct RideNavApp: App {
    @AppStorage("googleKey") var key = ""
    init() { if !googleKey.isEmpty { GMSServices.provideAPIKey(googleKey) } }
    var body: some Scene {
        WindowGroup {
            Group {
                if key.isEmpty { KeyScreen() }
                else { Dashboard() }
            }.preferredColorScheme(.dark)
        }
    }
}
struct KeyScreen: View {
    @State private var typed = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Google Maps API key") {
                    SecureField("Paste your key",text:$typed).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Save") {
                        let k = typed.trimmingCharacters(in:.whitespacesAndNewlines)
                        GMSServices.provideAPIKey(k)
                        UserDefaults.standard.set(k,forKey:"googleKey")
                    }.disabled(typed.trimmingCharacters(in:.whitespacesAndNewlines).count < 30)
                }
                Section { Text("The key stays on this iPhone. Enable Navigation SDK and Places API (New) for it in Google Cloud.") }
            }.navigationTitle("RideNav setup")
        }
    }
}
extension Color {
    static let signal = Color(red:0.23,green:1,blue:0.78)
    static let midnight = Color(red:0.018,green:0.029,blue:0.058)
    static let electric = Color(red:0.09,green:0.4,blue:1)
}
extension View {
    func panel() -> some View {
        padding(16).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).stroke(.white.opacity(0.09)))
    }
    func primaryAction() -> some View {
        font(.headline).frame(maxWidth:.infinity,minHeight:36).foregroundStyle(.white)
    }
}
struct Dashboard: View {
    @StateObject private var nav = Nav()
    @State private var tab = 0
    @State private var search = false
    @State private var slot = ""
    @State private var query = ""
    @State private var ending = false
    @AppStorage("name") var name = "Pranesh"
    @AppStorage("hideLive") var hideLive = false
    @Environment(\.scenePhase) var phase
    var body: some View {
        TabView(selection:$tab) {
            home.tabItem { Label("Home",systemImage:"house.fill") }.tag(0)
            navigation.tabItem { Label("Navigate",systemImage:"location.fill") }.tag(1)
            History(nav:nav).tabItem { Label("Rides",systemImage:"chart.xyaxis.line") }.tag(2)
            device.tabItem { Label("Device",systemImage:"display") }.tag(3)
            settings.tabItem { Label("Settings",systemImage:"gearshape.fill") }.tag(4)
        }
        .tint(.signal)
        .sheet(isPresented:$search) { searchView }
        .onChange(of:phase) { if phase == .active { nav.refresh() } }
        .alert("RideNav",isPresented:Binding(get:{ !nav.errorText.isEmpty },set:{ if !$0 { nav.errorText = "" } })) {
            Button("OK") { nav.errorText = "" }
        } message: { Text(nav.errorText) }
    }
    var greeting: String {
        let h = Calendar.current.component(.hour,from:Date())
        return h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
    }
    var badge: some View {
        HStack(spacing:6) {
            Circle().fill(nav.linked ? Color.signal : Color.orange).frame(width:7,height:7)
            Text("ZARAA · " + nav.linkText).font(.caption2.bold())
        }.padding(9).background(.thinMaterial,in:Capsule())
    }
    func open(_ key:String = "") {
        if nav.active { tab = 1; return }
        slot = key
        query = ""
        nav.suggestions = []
        search = true
    }
    func choose(_ p:Place) {
        search = false
        if slot == "Favourites" {
            nav.garage.favourites.removeAll { $0.id == p.id }
            nav.garage.favourites.insert(p,at:0)
        } else if !slot.isEmpty { nav.garage.slots[slot] = p }
        nav.save()
        slot = ""
        if !nav.active { nav.plan(p) }
        tab = 1
    }
    var searchButton: some View {
        Button { open() } label: {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.signal)
                Text(nav.active ? "Return to ride" : "Where to?").font(.headline)
                Spacer()
                Image(systemName:"arrow.up.right").foregroundStyle(.secondary)
            }.padding(.horizontal,18).frame(height:54).foregroundStyle(.white)
        }.buttonStyle(.plain).glassEffect(.regular.interactive(),in:.capsule)
    }
    var home: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack {
                    Label("RideNav",systemImage:"location.north.fill").font(.headline.italic()).foregroundStyle(Color.signal)
                    Spacer()
                    Button { tab = 3 } label: { badge }.buttonStyle(.plain)
                }
                VStack(alignment:.leading,spacing:5) {
                    Text("\(greeting), \(name) 👋").font(.title2.bold())
                    Text("Ready for your next ride?").foregroundStyle(.secondary)
                }
                VStack(spacing:10) {
                    Image("R15").resizable().scaledToFit().accessibilityLabel("Blue Yamaha R15 V4")
                    HStack {
                        Text("YAMAHA  /  R15 V4").font(.caption.bold().italic())
                        Spacer()
                        Label(nav.city,systemImage:"location.fill").lineLimit(1)
                    }.padding(.horizontal)
                    HStack {
                        Image(systemName:"cloud.sun.fill")
                        if nav.weatherOn { Text(nav.weather) }
                        else { Button("Enable weather") { tab = 4 } }
                        Spacer()
                    }.padding(.horizontal).padding(.bottom,14)
                }.font(.caption).background(.black,in:RoundedRectangle(cornerRadius:22)).clipShape(RoundedRectangle(cornerRadius:22))
                searchButton
                HStack {
                    shortcut("Home","house.fill")
                    shortcut("Office","briefcase.fill")
                    shortcut("Favourites","star.fill")
                }
                Button {
                    if !nav.active { nav.start(free:true) }
                    tab = 1
                } label: { Label(nav.active ? "View current ride" : "Start a Ride",systemImage:"play.fill").primaryAction() }
                    .buttonStyle(.glassProminent).tint(.electric)
                HStack { Text("This week").bold(); Spacer(); Button("All rides") { tab = 2 } }
                Summary(rides:nav.garage.rides.filter { Calendar.current.isDate($0.start,equalTo:Date(),toGranularity:.weekOfYear) }).panel()
                Text("Recent destinations").font(.headline)
                if nav.garage.recent.isEmpty { Text("Your destinations appear here after you start navigation.").font(.subheadline).foregroundStyle(.secondary) }
                ForEach(nav.garage.recent) { p in
                    Button { slot = ""; choose(p) } label: { Label(p.name,systemImage:"clock.arrow.circlepath") }
                }
            }.padding(20)
        }.background(LinearGradient(colors:[.electric.opacity(0.25),.midnight,.midnight],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea())
    }
    func shortcut(_ key:String,_ symbol:String) -> some View {
        Button {
            if let p = nav.garage.slots[key] { slot = ""; choose(p) }
            else { open(key) }
        } label: {
            VStack(spacing:8) {
                Image(systemName:symbol).font(.title3).foregroundStyle(Color.signal)
                Text(key).font(.caption.bold()).foregroundStyle(.white)
            }.frame(maxWidth:.infinity).padding(.vertical,12).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:17))
        }.contextMenu { Button("Set " + key) { open(key) } }
    }
    var searchView: some View {
        NavigationStack {
            List {
                if let p = nav.coordinate(query) {
                    Button("Use coordinates") { choose(p) }
                }
                ForEach(nav.suggestions) { s in
                    Button { choose(Place(name:s.title,placeID:s.id)) } label: {
                        VStack(alignment:.leading) {
                            Text(s.title).foregroundStyle(.primary)
                            Text(s.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if !nav.suggestions.isEmpty { Text("Powered by Google").font(.caption2).foregroundStyle(.secondary) }
                if query.isEmpty {
                    Section("Favourites") {
                        ForEach(nav.garage.favourites) { p in
                            Button(p.name) { if slot == "Favourites" { slot = "" }; choose(p) }
                        }.onDelete { nav.garage.favourites.remove(atOffsets:$0); nav.save() }
                    }
                    Section("Recent") {
                        ForEach(nav.garage.recent) { p in Button(p.name) { choose(p) } }
                    }
                }
            }.searchable(text:$query,placement:.navigationBarDrawer(displayMode:.always),prompt:"Place or latitude, longitude")
            .onChange(of:query) { nav.suggest(query) }
            .navigationTitle(slot.isEmpty ? "Where to?" : "Save to " + slot)
            .toolbar { Button("Close") { search = false } }
        }.presentationDetents([.large])
    }
    var navigation: some View {
        VStack(spacing:0) {
            if !nav.active { searchButton.padding(.horizontal).padding(.vertical,6) }
            GoogleMapHost(mapView:nav.mapView)
            VStack(spacing:8) {
                if nav.active {
                    Button("Recenter") { nav.recenter() }.buttonStyle(.bordered)
                    riding
                }
                else if let d = nav.destination { plan(d) }
                else {
                    Text("Search above, or long-press the map").font(.caption)
                    Button { nav.start(free:true) } label: { Label("Start a Ride",systemImage:"play.fill").primaryAction() }.buttonStyle(.glassProminent).tint(.electric)
                }
            }.padding(10)
        }
        .background(Color.midnight)
    }
    func plan(_ d:Place) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(d.name).font(.headline).lineLimit(1)
                Spacer()
                Button { slot = "Favourites"; choose(d) } label: { Image(systemName:"star") }
                Button { nav.clearPlan() } label: { Image(systemName:"xmark.circle.fill") }
            }
            if nav.ready {
                Text("Google two-wheeler route · Tap a grey route on the map to change").font(.caption)
                Button { nav.start() } label: { Text("Start navigation").primaryAction() }.buttonStyle(.glassProminent).tint(.electric)
            } else {
                HStack { Text(nav.status); Spacer(); Button("Retry") { nav.plan(d) } }
            }
        }.panel()
    }
    var riding: some View {
        VStack(spacing:12) {
            HStack {
                Text("\(nav.speedNow)").font(.system(size:38,weight:.bold,design:.rounded)).monospacedDigit()
                Text("km/h").font(.caption)
                Spacer()
                VStack(alignment:.trailing) {
                    Text(nav.gps).font(.caption)
                    badge
                }
            }
            if nav.destination != nil { ProgressView(value:nav.progress) }
            HStack {
                Text(nav.cue.footer).font(.subheadline.bold()).minimumScaleFactor(0.75)
                Spacer()
                Button("End",role:.destructive) { ending = true }.buttonStyle(.bordered)
            }
        }.panel().confirmationDialog("End and save this ride?",isPresented:$ending,titleVisibility:.visible) {
            Button("End and save",role:.destructive) { nav.stop(); tab = 2 }
        }
    }
    var device: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        badge
                        Spacer()
                        Button(nav.linked ? "Disconnect" : "Connect") { nav.connect(!nav.linked) }
                    }
                    if let image = nav.preview {
                        Image(uiImage:image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:14))
                    }
                    if !nav.active {
                        Button("Test display") { nav.card("Display test  •  320 × 240") }
                    }
                    Text(nav.acknowledged ? "Frame confirmation active" : "Standard BLE mode").font(.caption)
                    Text("Last encoded frame  ·  \(nav.frameBytes) / 30,000 bytes").font(.caption.monospacedDigit())
                } header: { Text("ZARAA  /  Live preview") }
                if !nav.active {
                    Section("Panel colour") {
                        Picker("Colour order",selection:$nav.profile) {
                            Text("Original RGB").tag(0)
                            Text("BGR").tag(1)
                            Text("RGB · swap bytes").tag(2)
                            Text("BGR · swap bytes").tag(3)
                        }.onChange(of:nav.profile) { if nav.linked { nav.testColours() } }
                        Button("Compare colour bars") { nav.testColours() }.disabled(!nav.linked)
                        Text("Match both rows on the TFT to red, green, blue, yellow, cyan and white. Start with Original RGB.").font(.caption)
                    }
                }
                Section("Navigation display") {
                    Toggle("Weather tile",isOn:$nav.weatherOn)
                    Text("Weather uses Open-Meteo with location rounded to 0.1°.").font(.caption)
                    Picker("Layout",selection:$nav.mode) {
                        Text("Arrow").tag(0)
                        Text("Minimal").tag(2)
                    }.pickerStyle(.segmented)
                    Picker("Theme",selection:$nav.theme) {
                        Text("Automatic").tag(0)
                        Text("Day").tag(1)
                        Text("Night").tag(2)
                    }
                }
            }.navigationTitle("Device")
        }
    }
    var settings: some View {
        NavigationStack {
            Form {
                Section("Rider") {
                    TextField("First name",text:$name)
                    ForEach(["Home","Office"],id:\.self) { key in
                        Button { open(key) } label: {
                            LabeledContent(key,value:nav.garage.slots[key]?.name ?? "Set location")
                        }.disabled(nav.active)
                    }
                }
                Section("Navigation") {
                    Toggle("Live Activities",isOn:Binding(get:{ !hideLive },set:{ hideLive = !$0 })).disabled(nav.active)
                    Text("Live Activities can show directions on the Lock Screen.").font(.caption)
                }
                Section("Weather") {
                    Toggle("Local weather",isOn:$nav.weatherOn)
                    Text("Shares coordinates rounded to 0.1° with Open-Meteo.").font(.caption)
                    Link("Weather data by Open-Meteo",destination:URL(string:"https://open-meteo.com/")!)
                }
                Section("Google") {
                    Button("Change API key",role:.destructive) { UserDefaults.standard.removeObject(forKey:"googleKey") }.disabled(nav.active)
                    Text("After saving a new key, close the app fully and open it again.").font(.caption)
                }
                Section("Privacy") {
                    Text("Rides are saved on this iPhone. Google provides search, maps and navigation. Weather uses Open-Meteo.")
                    Button("Clear recent destinations",role:.destructive) { nav.garage.recent = []; nav.save() }
                    Link("iPhone permissions",destination:URL(string:UIApplication.openSettingsURLString)!)
                }
            }.navigationTitle("Settings")
        }
    }
}
struct Summary: View {
    let rides:[Ride]
    var body: some View {
        HStack {
            stat(km(rides.reduce(0){$0+$1.metres}),"Distance")
            Spacer()
            stat(clock(rides.reduce(0){$0+$1.duration}),"Duration")
            Spacer()
            stat("\(rides.count)","Rides")
        }
    }
    func stat(_ value:String,_ title:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(Color.signal).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}
struct History: View {
    @ObservedObject var nav:Nav
    var body: some View {
        NavigationStack {
            List {
                Summary(rides:nav.garage.rides)
                if nav.garage.rides.isEmpty {
                    ContentUnavailableView("No saved rides",systemImage:"motorcycle",description:Text("Start a ride from Home to record your first trip."))
                }
                ForEach(nav.garage.rides) { ride in
                    NavigationLink {
                        RideDetails(ride:ride)
                    } label: {
                        VStack(alignment:.leading,spacing:7) {
                            Text(ride.name).font(.headline)
                            Text(ride.start.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            Text(km(ride.metres) + "  ·  " + clock(ride.duration)).foregroundStyle(Color.signal)
                        }
                    }
                }.onDelete { nav.garage.rides.remove(atOffsets:$0); nav.save() }
            }.navigationTitle("Rides").toolbar { EditButton() }
        }
    }
}
struct RideDetails: View {
    let ride:Ride
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                if ride.points.count > 1 {
                    GoogleTrack(points:ride.points.map(\.coordinate)).frame(height:270).clipShape(RoundedRectangle(cornerRadius:22))
                    Text("Speed · km/h").bold()
                    Chart(ride.points,id:\.date) { p in
                        LineMark(x:.value("Time",p.date),y:.value("Speed",p.speed)).foregroundStyle(Color.signal)
                    }.frame(height:160)
                } else { Text("Too few GPS samples for a track.") }
                VStack(spacing:14) {
                    LabeledContent("Distance",value:km(ride.metres))
                    LabeledContent("Duration",value:clock(ride.duration))
                    LabeledContent("Moving time",value:clock(ride.moving))
                    LabeledContent("Average speed",value:"\(Int(ride.average)) km/h")
                    LabeledContent("Peak speed",value:"\(Int(ride.peak)) km/h")
                }.panel()
            }.padding()
        }.navigationTitle(ride.name)
    }
}

// The one navigation map, owned by Nav so guidance continues when this tab is hidden.
struct GoogleMapHost: UIViewRepresentable {
    let mapView: GMSMapView
    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        attach(to: box)
        return box
    }
    func updateUIView(_ box: UIView, context: Context) { if mapView.superview !== box { attach(to: box) } }
    private func attach(to box: UIView) {
        mapView.removeFromSuperview()
        mapView.frame = box.bounds
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(mapView)
    }
}
struct GoogleTrack: UIViewRepresentable {
    let points: [CLLocationCoordinate2D]
    func makeUIView(context: Context) -> GMSMapView {
        let map = GMSMapView(frame: .zero)
        let path = GMSMutablePath()
        points.forEach { path.add($0) }
        let line = GMSPolyline(path: path)
        line.strokeWidth = 5
        line.strokeColor = .systemBlue
        line.map = map
        if let first = points.first {
            map.camera = GMSCameraPosition(target: first, zoom: 14)
        }
        return map
    }
    func updateUIView(_ map: GMSMapView, context: Context) {}
}
