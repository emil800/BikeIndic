import SwiftUI
import CoreBluetooth
import CoreMotion
import Combine

class BikeController: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var centralManager: CBCentralManager!
    private var bikePeripheral: CBPeripheral?
    private var targetCharacteristic: CBCharacteristic?
    
    let serviceUUID = CBUUID(string: "12345678-1234-5678-1234-567812345678")
    let charUUID    = CBUUID(string: "12345678-1234-5678-1234-567812345679")

    private let motionManager = CMMotionManager()
    
    @Published var status = "Initializing..."
    @Published var lastSentMode: UInt8 = 0
    @Published var isConnected = false
    @Published var isAutoMode = false

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    func startScanning() {
        if centralManager.state == .poweredOn {
            status = "Scanning..."
            centralManager.scanForPeripherals(withServices: [serviceUUID], options: nil)
        }
    }

    func sendMode(_ mode: UInt8) {
        DispatchQueue.main.async {
            self.isAutoMode = (mode != 0)
            self.lastSentMode = mode
        }
        writeToDevice(mode)
    }

    func disconnect() {
        if let peripheral = bikePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
    }

    private func writeToDevice(_ mode: UInt8) {
        guard let peripheral = bikePeripheral, let char = targetCharacteristic else { return }
        let data = Data([mode])
        peripheral.writeValue(data, for: char, type: .withResponse)
    }

    func startMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 0.2
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] (motion, error) in
            guard let self = self, let motion = motion, self.isAutoMode else { return }
            let roll = motion.attitude.roll * (180 / .pi)
            var newMode: UInt8 = 1
            if roll > 25 { newMode = 2 }
            else if roll < -25 { newMode = 3 }
            if newMode != self.lastSentMode {
                self.writeToDevice(newMode)
                DispatchQueue.main.async { self.lastSentMode = newMode }
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { startScanning() }
        else { status = "Bluetooth Off" }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        bikePeripheral = peripheral
        bikePeripheral?.delegate = self
        centralManager.stopScan()
        centralManager.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        DispatchQueue.main.async {
            self.status = "Connected"
            self.isConnected = true
        }
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        DispatchQueue.main.async {
            self.status = "Disconnected"
            self.isConnected = false
            self.lastSentMode = 0
            self.isAutoMode = false
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let services = peripheral.services {
            for service in services { peripheral.discoverCharacteristics([charUUID], for: service) }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let chars = service.characteristics {
            for char in chars where char.uuid == charUUID {
                targetCharacteristic = char
                startMotionUpdates()
            }
        }
    }
}

struct ContentView: View {
    @StateObject var controller = BikeController()

    var body: some View {
        GeometryReader { geo in // Detects screen size
            VStack(spacing: geo.size.height * 0.02) {
                // Header
                VStack {
                    Text("BIKE INDICATOR")
                        .font(.system(size: geo.size.width * 0.07, weight: .black))
                    Text(controller.status.uppercased())
                        .font(.caption).bold()
                        .foregroundColor(controller.isConnected ? .green : .red)
                }
                .padding(.top, geo.size.height * 0.05)

                Spacer()

                // Main Display Icon
                ZStack {
                    Circle()
                        .stroke(lineWidth: 6)
                        .frame(width: geo.size.width * 0.4, height: geo.size.width * 0.4)
                        .foregroundColor(getDisplayColor().opacity(0.2))
                    
                    Image(systemName: getIconName())
                        .font(.system(size: geo.size.width * 0.2))
                        .foregroundColor(getDisplayColor())
                }

                Text(getModeText())
                    .font(.headline)
                
                Spacer()

                // Direction Controls
                HStack(spacing: 12) {
                    ControlButton(title: "LEFT", icon: "arrow.left", color: .orange) { controller.sendMode(2) }
                    ControlButton(title: "FWD", icon: "arrow.up", color: .green) { controller.sendMode(1) }
                    ControlButton(title: "RIGHT", icon: "arrow.right", color: .orange) { controller.sendMode(3) }
                }
                .padding(.horizontal)

                // System Controls
                HStack(spacing: 12) {
                    // Power Off Button
                    Button(action: { controller.sendMode(0) }) {
                        Label("OFF", systemImage: "power")
                            .font(.subheadline).bold()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Color.red)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }

                    // Toggle Connect/Disconnect Button
                    if controller.isConnected {
                        Button(action: { controller.disconnect() }) {
                            Label("EJECT", systemImage: "antenna.radiowaves.left.and.right.slash")
                                .font(.subheadline).bold()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Color.gray)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                        }
                    } else {
                        Button(action: { controller.startScanning() }) {
                            Label("CONNECT", systemImage: "arrow.clockwise")
                                .font(.subheadline).bold()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, geo.size.height * 0.05)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(Color(white: 0.1).ignoresSafeArea())
            .preferredColorScheme(.dark)
        }
    }

    func getIconName() -> String {
        switch controller.lastSentMode {
        case 1: return "arrow.up.circle.fill"
        case 2: return "arrow.right.circle.fill"
        case 3: return "arrow.left.circle.fill"
        default: return "power.circle.fill"
        }
    }

    func getDisplayColor() -> Color {
        if !controller.isConnected { return .gray }
        switch controller.lastSentMode {
        case 1: return .green
        case 2, 3: return .orange
        default: return .red
        }
    }

    func getModeText() -> String {
        if !controller.isConnected { return "DISCONNECTED" }
        switch controller.lastSentMode {
        case 1: return "FORWARD"
        case 2: return "RIGHT"
        case 3: return "LEFT"
        default: return "SYSTEM OFF"
        }
    }
}

struct ControlButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.title3)
                Text(title)
                    .font(.system(size: 10, weight: .bold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(color)
            .foregroundColor(.white)
            .cornerRadius(12)
        }
    }
}
