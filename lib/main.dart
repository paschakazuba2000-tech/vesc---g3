Future<void> _connectBle() async {
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 4));
    FlutterBluePlus.scanResults.listen((results) async {
      for (var r in results) {
        if (r.device.platformName.toUpperCase().contains('VESC') ||
            r.advertisementData.serviceUuids.contains(serviceUuid)) {
          await FlutterBluePlus.stopScan();
          await r.device.connect();
          var services = await r.device.discoverServices();
          for (var s in services) {
            if (s.uuid == serviceUuid) {
              for (var c in s.characteristics) {
                if (c.uuid == rxUuid) rxBleChar = c;
                if (c.uuid == txUuid) {
                  await c.setNotifyValue(true);
                  c.lastValueStream.listen(_onDataReceived);
                }
              }
            }
          }
          setState(() => connectedBleDevice = r.device);
          _startTelemetryLoop();
          break;
        }
      }
    });
  }

  void _applyPreset(String name, double bat, double mot, double spd) {
    setState(() {
      activePreset = name;
      batCurrentLimit = bat;
      motCurrentLimit = mot;
      speedLimitKmh = spd;
    });
    _saveSettings();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Режим «$name»: Батарея ${bat.toInt()}А, Фаза ${mot.toInt()}А, Макс ${spd.toInt()} км/ч')),
    );
  }

  int _getBatteryPercent() {
    double pct = ((voltage - 42.0) / (58.8 - 42.0)) * 100.0;
    return pct.clamp(0, 100).toInt();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('KUGOO G3 • VESC БК'),
        actions: [
          IconButton(
            icon: Icon(
              Icons.usb,
              color: isUsbConnected ? Colors.greenAccent : Colors.orangeAccent,
            ),
            tooltip: 'Подключить по кабелю USB OTG',
            onPressed: _connectUsb,
          ),
          IconButton(
            icon: Icon(
              connectedBleDevice != null ? Icons.bluetooth_connected : Icons.bluetooth,
              color: connectedBleDevice != null ? Colors.greenAccent : Colors.orangeAccent,
            ),
            tooltip: 'Подключить по Bluetooth',
            ),
        const SizedBox(height: 20),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.orangeAccent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          icon: const Icon(Icons.save),
          label: const Text('СОХРАНИТЬ ПРОФИЛЬ ОФЛАЙН', style: TextStyle(fontWeight: FontWeight.bold)),
          onPressed: () {
            _saveSettings();
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Настройки сохранены в память устройства!')));
          },
        ),
      ],
    );
  }

  Widget _statTile(String label, String val, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: const Color(0xFF1A1A1E), borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Icon(icon, color: Colors.orangeAccent, size: 22),
          const SizedBox(height: 4),
          Text(val, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ],
      ),
    );
  }

  Widget _presetBtn(String name, double bat, double mot, double spd) {
    bool active = activePreset == name;
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: active ? Colors.orangeAccent : const Color(0xFF242429),
        foregroundColor: active ? Colors.black : Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      ),
      onPressed: () => _applyPreset(name, bat, mot, spd),
      child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }

  Widget _sliderRow(String title, double val, double min, double max, String unit, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text('$title: ${val.toInt()} $unit'),
        Slider(
          value: val,
          min: min,
          max: max,
          divisions: (max - min).toInt(),
          activeColor: Colors.orangeAccent,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
