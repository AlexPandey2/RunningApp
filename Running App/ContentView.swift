//
//  ContentView.swift
//  Running App
//
//  Created by Alex on 30/08/2025.
//

import MapKit
import SwiftUI
import CoreLocation


class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    
    @Published var prevLocation: CLLocation?
    @Published var lastLocation: CLLocation?
    
    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.delegate = self
        manager.activityType = .fitness
        manager.requestWhenInUseAuthorization()
    }
    
    func start() {
        manager.startUpdatingLocation()
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            prevLocation = lastLocation
            DispatchQueue.main.async {
                self.lastLocation = location
            }
        }
    }
    
}

struct Run: Identifiable, Codable {
    let id: UUID
    let date: Date
    let duration: TimeInterval
    let distance: Double
    let splits: [Split]
    let coordinates: [[CodableCoordinate]]
    
    init(id: UUID = UUID(),
         date: Date,
         duration: TimeInterval,
         distance: Double,
         splits: [Split] = [],
         coordinates: [[CodableCoordinate]] = [[]]
    ) {
        self.id = id
        self.date = date
        self.duration = duration
        self.distance = distance
        self.splits = splits
        self.coordinates = coordinates
    }
}
extension Run {
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    var formattedDuration: String {
        let hrs = Int(duration) / 3600
        let mins = (Int(duration) % 3600) / 60
        let secs = Int(duration) % 60
        
        if hrs > 0 {
            return String(format: "%02d:%02d:%02d", hrs, mins, secs)
        } else {
            return String(format: "%02d:%02d", mins, secs)
        }
    }
    
    var formattedDistance: String {
        if distance < 1000 {
            return String(format: "%.0f m", distance)
        } else {
            return String(format: "%.2f km", distance / 1000)
        }
    }
    
    var clSegments: [[CLLocationCoordinate2D]] {
        coordinates.map { $0.map { $0.clCoordinate } }
    }
}

struct CodableCoordinate: Codable {
    let latitude: Double
    let longitude: Double
    
    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    init(_ coord: CLLocationCoordinate2D) {
        self.latitude = coord.latitude
        self.longitude = coord.longitude
    }
}

struct Split: Identifiable, Codable {
    let id = UUID()
    let kilometre: Int
    let duration: TimeInterval
    let pace: Double
}
extension Split {
    var formattedPace: String {
        let minutes = Int(pace) / 60
        let seconds = Int(pace) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

class RunStorage {
    static let shared = RunStorage()
    
    private init() {}
    
    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("runs.json")
    }
    
    func save(runs: [Run]) {
        do {
            let data = try JSONEncoder().encode(runs)
            try data.write(to: fileURL)
        }
        catch {
            print("Error saving runs: \(error)")
        }
    }
    
    func load() -> [Run] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([Run].self, from: data)
        } catch {
            print("Error loading runs: \(error)")
            return []
        }
    }
    
    func clear() {
        save(runs: [])
    }
}

struct ContentView: View {
    
    @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var segmentCoords: [[CLLocationCoordinate2D]] = [[]]
    @StateObject private var locationManager = LocationManager()
    
    @State var isTimerRunning = false
    @State var started = false
    @State var paused = false
    @State var storedTime = 0.00
    @State private var startTime = Date()
    @State private var timerString = "00:00"
    @State private var distance = 0.00
    @State var startBtnText = "Start Run"
    @State private var showPopover = false
    let timer = Timer.publish(every: 0.01, on: .main, in: .common).autoconnect()
    
    @State private var splits: [Split] = []
    @State private var codableSegCoords: [[CodableCoordinate]] = [[]]
    @State private var lastKM: Int = 0
    
    func checkNewSplit() {
        let kmCompleted = Int(distance/1000)
        if kmCompleted > lastKM {
            let splitDuration: TimeInterval
            let currentTime = Date().timeIntervalSince(self.startTime)+storedTime
            if let lastSplit = self.splits.last {
                splitDuration = currentTime - lastSplit.duration
            }
            else {
                splitDuration = currentTime
            }
            let newSplit = Split(
                kilometre: kmCompleted,
                duration: currentTime,
                pace: splitDuration
            )
            self.splits.append(newSplit)
            lastKM = kmCompleted
        }
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                
                Button(action: {
                    if !started {
                        startTime = Date()
                        started.toggle()
                        isTimerRunning.toggle()
                        self.startBtnText = "Pause Run"
                    }
                    else {
                        if !paused {
                            self.startBtnText = "Resume Run"
                            isTimerRunning.toggle()
                            storedTime += Date().timeIntervalSince(startTime)
                            paused.toggle()
                        }
                        else {
                            startTime = Date()
                            self.startBtnText = "Pause Run"
                            isTimerRunning.toggle()
                            paused.toggle()
                        }
                    }
                    
                }) {
                    Text(startBtnText)
                }.buttonStyle(.bordered)
                
                Button(action : {
                    if started {
                        showPopover = true
                        self.startBtnText = "Resume Run"
                        paused = true
                        isTimerRunning = false
                        storedTime += Date().timeIntervalSince(startTime)
                    }
                }) {
                    Text("Stop Run")
                }
                .buttonStyle(.bordered)
                .confirmationDialog("Do you want to save your run?",
                                    isPresented: $showPopover,
                                    titleVisibility: .visible) {
                    Button("Save Run") {
                        var runs = RunStorage.shared.load()
                        let newRun = Run(date: Date(), duration: storedTime, distance: distance, splits: self.splits, coordinates: codableSegCoords)
                        runs.append(newRun)
                        RunStorage.shared.save(runs: runs)
                        
                        storedTime = 0
                        self.timerString = "00:00"
                        started = false
                        isTimerRunning = false
                        paused = false
                        self.startBtnText = "Start Run"
                        segmentCoords.removeAll()
                        distance = 0.00
                        self.splits = []
                        codableSegCoords.removeAll()
                    }
                    Button("Discard Run", role: .destructive) {
                        storedTime = 0
                        self.timerString = "00:00"
                        started = false
                        isTimerRunning = false
                        paused = false
                        self.startBtnText = "Start Run"
                        segmentCoords.removeAll()
                        distance = 0.00
                        self.splits = []
                        codableSegCoords.removeAll()
                    }
                    Button("Cancel", role: .cancel) {
                        
                    }
                }
                
                Text("Time: "+self.timerString)
                    .onReceive(timer) { _ in
                        if self.isTimerRunning {
                            let currentTime = Date().timeIntervalSince(self.startTime)+storedTime
                            let hrs = Int(currentTime) / 3600
                            let mins = (Int(currentTime) % 3600) / 60
                            let secs = Int(currentTime) % 60
                            
                            if hrs > 0 {
                                timerString = String(format: "%02d:%02d:%02d", hrs, mins, secs)
                            }
                            else {
                                timerString = String(format: "%02d:%02d", mins, secs)
                            }
                        }
                    }
                
                Text("Distance: "+String(format: "%.2f",
                                         self.distance/1000)+"km")
                
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    if segmentCoords.count == 1 {
                        MapPolyline(coordinates: segmentCoords[0])
                            .stroke(.blue, lineWidth: 4)
                    }
                    else {
                        ForEach(0..<segmentCoords.count, id: \.self) { i in
                            MapPolyline(coordinates: segmentCoords[i])
                                .stroke(.blue, lineWidth: 4)
                        }
                    }
                    
                }
                .mapControls{
                    MapUserLocationButton()
                }
                .onAppear{
                    locationManager.start()
                }
                .onChange(of: locationManager.lastLocation) { newLocation in
                    if let location = newLocation {
                        if started {
                            if paused {
                                segmentCoords.append([])
                                codableSegCoords.append([])
                            }
                            else {
                                if segmentCoords.isEmpty {
                                    segmentCoords.append([])
                                    codableSegCoords.append([])
                                }
                                segmentCoords[segmentCoords.count - 1].append(location.coordinate)
                                codableSegCoords[codableSegCoords.count - 1].append(CodableCoordinate(location.coordinate))
                                if let prev = locationManager.prevLocation {
                                    let delta = location.distance(from: prev)
                                    self.distance += delta
                                }
                            }
                            checkNewSplit()
                        }
                    }
                }
                    .edgesIgnoringSafeArea(.all)
                    .frame(width: 400, height: 400)
                NavigationLink(destination: RunHistoryScreen()) {
                    Text("View Run History")
                }.buttonStyle(.bordered)
                                
            }
            .padding()
            .navigationTitle("Home")
        }
        
    }
}

struct RunHistoryScreen: View {
    @State private var runs: [Run] = []
    @State private var showClearConfirmation = false
    
    var body: some View {
        VStack(spacing: 20) {
            if runs.isEmpty {
                Text("No Runs Yet!")
                    .foregroundColor(.secondary)
            }
            else {
                List(runs) { run in
                    NavigationLink(destination: RunInfoScreen(run: run)) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(run.formattedDate)
                                .font(.headline)
                            HStack {
                                Text("Duration: \(run.formattedDuration)")
                                Spacer()
                                Text("Distance: \(run.formattedDistance)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Button("Clear Run History", role: .destructive) {
                    showClearConfirmation = true
                }
                .buttonStyle(.bordered)
                .confirmationDialog("Are you sure? This action cannot be undone.", isPresented: $showClearConfirmation,
                                    titleVisibility: .visible) {
                    Button("Delete All Runs", role: .destructive) {
                        RunStorage.shared.clear()
                        runs = []
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
            Spacer()
            
        }
        .onAppear {
            runs = RunStorage.shared.load()
        }
        .navigationTitle("Run History")
    }
}

func formatPace(_ pace: TimeInterval) -> String {
    let minutes = Int(pace) / 60
    let seconds = Int(pace) % 60
    return String(format: "%d:%02d", minutes, seconds)
}

struct RunInfoScreen: View {
    let run: Run
    @State private var camera: MapCameraPosition = .automatic
    
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            
            Text("Run Summary").font(.largeTitle)
            
            Text("Date: \(run.formattedDate)")
            Text("Duration: \(run.formattedDuration)")
            Text("Distance: \(run.formattedDistance)")
            
            Divider()
            
            Text("Route")
                .font(.headline)
            
            let segments = run.clSegments
            
            if !segments.isEmpty {
                Map(position: $camera) {
                    ForEach(segments.indices, id: \.self) { index in
                        let segment = segments[index]
                        MapPolyline(coordinates: segment)
                            .stroke(Color.blue, lineWidth: 3)
                    }
                    
                    if let first = segments.first?.first {
                        Annotation("Start", coordinate: first) {
                            Image(systemName: "flag.fill").foregroundColor(.green)
                        }
                    }
                    
                    if let last = segments.last?.last {
                        Annotation("End", coordinate: last) {
                            Image(systemName: "flag.checkered").foregroundColor(.red)
                        }
                    }
                }
                .frame(height: 250)
                .cornerRadius(12)
            } else {
                Text("No route data available")
            }
            
            Divider()
            
            Text("Splits")
                .font(.headline)
            
            if run.splits.isEmpty {
                Text("No splits recorded")
            }
            else {
                List(run.splits) { split in
                    HStack {
                        Text("KM \(split.kilometre):")
                        Spacer()
                        Text("Pace: \(split.formattedPace)/km")
                    }
                }
            }
            Spacer()
        }
        .padding()
        .navigationTitle("Run Info")
    }
    
}


#Preview {
    ContentView()
}
