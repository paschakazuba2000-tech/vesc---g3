import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  WakelockPlus.enable();
  runApp(const VescG3App());
}

class VescG3App extends StatelessWidget {
  const VescG3App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kugoo G3 VESC БК',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E0E10),
        primaryColor: Colors.orangeAccent,
        colorScheme: const ColorScheme.dark(primary: Colors.orangeAccent, secondary: Colors.deepOrange),
      ),
      home: const DashboardScreen(),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _tabIndex = 0;
  int motorPolePairs = 15;
  double wheelDiameterInches = 10.0;

  double speedKmh = 0.0, voltage = 52.0, batteryCurrent = 0.0, motorCurrent = 0.0, tempMosfet = 25.0;
  String activePreset = 'Город';
  double batCurrentLimit = 30.0, motCurrentLimit = 65.0, speedLimitKmh = 60.0;
  bool dualControllerMode = false, frontWheelActive = true, isUsbConnected = false;

  BluetoothDevice? connectedBleDevice;
  BluetoothCharacteristic? rxBleChar;
  SerialPort? _serialPort;
  SerialPortReader? _serialReader;
  StreamSubscription<Uint8List>? _usbSub;
  Timer? _telemetryTimer;
  final List<int> _rxBuffer = [];

  final Guid serviceUuid = Guid("6e400001-b5a3-f393-e0a9-e50e24dcca9e");
  final Guid rxUuid = Guid("6e400002-b5a3-f393-e0a9-e50e24dcca9e");
  final Guid txUuid = Guid("6e400003-b5a3-f393-e0a9-e50e24dcca9e");

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    _usbSub?.cancel();
    _serialPort?.close();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      activePreset = prefs.getString('preset') ?? 'Город';
      batCurrentLimit = prefs.getDouble('batLimit') ?? 30.0;
      motCurrentLimit = prefs.getDouble('motLimit') ?? 65.0;
      speedLimitKmh = prefs.getDouble('spdLimit') ?? 60.0;
      dualControllerMode = prefs.getBool('dualMode') ?? false;
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('preset', activePreset);
    await prefs.setDouble('batLimit', batCurrentLimit);
    await prefs.setDouble('motLimit', motCurrentLimit);
    await prefs.setDouble('spdLimit', speedLimitKmh);
    await prefs.setBool('dualMode', dualControllerMode);
  }

  int _crc16(List<int> data) {
    int crc = 0;
    for (int b in data) {
      crc ^= (b << 8);
      for (int i = 0; i < 8; i++) {
        crc = ((crc & 0x8000) != 0) ? ((crc << 1) ^ 0x1021) & 0xFFFF : (crc << 1) & 0xFFFF;
      }
    }
    return crc;
  }

  Uint8List _buildVescPacket(List<int> payload) {
    int crc = _crc16(payload);
    return Uint8List.fromList([2, payload.length, ...payload, (crc >> 8) & 0xFF, crc & 0xFF, 3]);
  }
    int pct = (((voltage - 42.0) / 16.8) * 100.0).clamp(0, 100).toInt();
    return Scaffold(
      appBar: AppBar(
        title: const Text('KUGOO G3 • VESC БК'),
        actions: [
          IconButton(icon: Icon(Icons.usb, color: isUsbConnected ? Colors.greenAccent : Colors.orangeAccent), onPressed: _connectUsb),
          IconButton(icon: Icon(Icons.bluetooth, color: connectedBleDevice != null ? Colors.greenAccent : Colors.orangeAccent), onPressed: _connectBle),
        ],
      ),
      body: _tabIndex == 0 ? Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _tile('Батарея', '${voltage.toStringAsFixed(1)} В ($pct%)', Icons.battery_std),
              _tile('Мощность', '${(voltage * batteryCurrent).toStringAsFixed(0)} Вт', Icons.bolt),
              _tile('Плата', '${tempMosfet.toStringAsFixed(0)} °C', Icons.thermostat),
            ]),
            Column(children: [
              Text(speedKmh.toStringAsFixed(1), style: const TextStyle(fontSize: 88, fontWeight: FontWeight.bold, color: Colors.orangeAccent)),
              const Text('КМ/Ч', style: TextStyle(fontSize: 18, letterSpacing: 3, color: Colors.grey)),
              Text('Мотор: ${motorCurrent.toStringAsFixed(1)} А | Батарея: ${batteryCurrent.toStringAsFixed(1)} А', style: const TextStyle(color: Colors.white70)),
            ]),
            Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                _btn('Эко', 15, 40, 35), _btn('Город', 25, 60, 55), _btn('Спорт', 35, 85, 75),
              ]),
              if (dualControllerMode) SwitchListTile(
                title: const Text('Передний привод (CAN)'),
                value: frontWheelActive,
                activeColor: Colors.orangeAccent,
                onChanged: (v) => setState(() => frontWheelActive = v),
              ),
            ]),
          ],
        ),
      ) : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _slider('Ток батареи', batCurrentLimit, 10, 50, 'А', (v) => setState(() => batCurrentLimit = v)),
          _slider('Фазный ток', motCurrentLimit, 20, 100, 'А', (v) => setState(() => motCurrentLimit = v)),
          _slider('Лимит скорости', speedLimitKmh, 20, 85, 'км/ч', (v) => setState(() => speedLimitKmh = v)),
          SwitchListTile(
            title: const Text('Два контроллера (CAN-шина)'),
            value: dualControllerMode,
            activeColor: Colors.orangeAccent,
            onChanged: (v) { setState(() => dualControllerMode = v); _saveSettings(); },
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
            onPressed: () { _saveSettings(); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Сохранено!'))); },
            child: const Text('СОХРАНИТЬ ПРОФИЛЬ ОФЛАЙН'),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tabIndex,
        onTap: (i) => setState(() => _tabIndex = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.speed), label: 'Приборка'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Настройки'),
        ],
      ),
    );
  }

  Widget _tile(String l, String v, IconData i) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: const Color(0xFF1A1A1E), borderRadius: BorderRadius.circular(12)),
    child: Column(children: [Icon(i, color: Colors.orangeAccent), Text(v, style: const TextStyle(fontWeight: FontWeight.bold)), Text(l, style: const TextStyle(fontSize: 11, color: Colors.grey))]),
  );
    Widget _btn(String n, double b, double m, double s) => ElevatedButton(
    style: ElevatedButton.styleFrom(backgroundColor: activePreset == n ? Colors.orangeAccent : const Color(0xFF242429), foregroundColor: activePreset == n ? Colors.black : Colors.white),
    onPressed: () => _applyPreset(n, b, m, s),
    child: Text(n),
  );

  Widget _slider(String t, double v, double min, double max, String u, ValueChanged<double> c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text('$t: ${v.toInt()} $u'), Slider(value: v, min: min, max: max, activeColor: Colors.orangeAccent, onChanged: c)],
  );
}
