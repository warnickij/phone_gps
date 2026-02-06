import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const PhoneGpsApp());
}

class PhoneGpsApp extends StatelessWidget {
  const PhoneGpsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Phone GPS',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const defaultUserId = 'Demo Test';
  static const defaultToken = 'dev-token-123';

  String userId = defaultUserId;
  String serverAddress = 'http://192.168.1.100:8000';
  bool active = false; // default Standby
  Position? lastPosition;
  Timer? updateTimer;
  int updateSeconds = 5; // adjustable during development
  bool lastSendSuccess = false;
  int recoveryCount = 0;

  late Directory recoveryDir;

  @override
  void initState() {
    super.initState();
    _initSettings();
    _ensureRecoveryDir();
  }

  Future<void> _initSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      serverAddress = prefs.getString('serverAddress') ?? serverAddress;
      active = prefs.getBool('active') ?? false;
      updateSeconds = prefs.getInt('updateSeconds') ?? updateSeconds;
    });
    if (active) _startTimer();
  }

  Future<void> _ensureRecoveryDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final rec = Directory('${dir.path}${Platform.pathSeparator}recovery');
    if (!(await rec.exists())) await rec.create(recursive: true);
    recoveryDir = rec;
    _updateRecoveryCount();
  }

  Future<void> _updateRecoveryCount() async {
    if (recoveryDir == null) return;
    final files = recoveryDir.listSync().whereType<File>().toList();
    setState(() => recoveryCount = files.length);
  }

  Future<void> _toggleActive() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      active = !active;
    });
    prefs.setBool('active', active);
    if (active) {
      await _requestPermissions();
      _startTimer();
    } else {
      _stopTimer();
    }
  }

  Future<void> _requestPermissions() async {
    await Permission.location.request();
    // For Android 11+ background location may be needed; prompt if needed.
  }

  void _startTimer() {
    _stopTimer();
    updateTimer = Timer.periodic(Duration(seconds: updateSeconds), (_) {
      _onTick();
    });
    // immediate fetch
    _onTick();
  }

  void _stopTimer() {
    updateTimer?.cancel();
    updateTimer = null;
  }

  Future<void> _onTick() async {
    try {
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.best);
      setState(() => lastPosition = pos);

      final payload = {
        'userId': userId,
        'token': defaultToken,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'latitude': pos.latitude,
        'longitude': pos.longitude,
      };

      final success = await _sendPayload(payload);
      setState(() => lastSendSuccess = success);
      if (success) {
        await _sendRecoveryFiles();
      }
    } catch (e) {
      setState(() {
        lastSendSuccess = false;
      });
    }
  }

  Future<bool> _sendPayload(Map<String, dynamic> payload) async {
    final url = Uri.parse('${serverAddress.replaceAll(RegExp(r'/$'), '')}/gps');
    final body = jsonEncode(payload);
    try {
      final resp = await http.post(url, headers: {'Content-Type': 'application/json'}, body: body).timeout(const Duration(seconds: 10));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return true;
      // failed
      await _writeRecoveryFile(body);
      await _updateRecoveryCount();
      return false;
    } catch (e) {
      await _writeRecoveryFile(body);
      await _updateRecoveryCount();
      return false;
    }
  }

  Future<void> _writeRecoveryFile(String body) async {
    final now = DateTime.now().toUtc().toIso8601String().replaceAll(':', '_');
    final file = File('${recoveryDir.path}${Platform.pathSeparator}gps_$now.json');
    await file.writeAsString(body);
  }

  Future<void> _sendRecoveryFiles() async {
    final files = recoveryDir.listSync().whereType<File>().toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      try {
        final contents = await file.readAsString();
        final payload = jsonDecode(contents) as Map<String, dynamic>;
        final success = await _sendPayload(payload);
        if (success) {
          await file.delete();
          await _updateRecoveryCount();
        } else {
          // if send failed, stop trying further to avoid thrashing
          break;
        }
      } catch (e) {
        // ignore and continue
      }
    }
  }

  Future<void> _editServerAddress() async {
    final controller = TextEditingController(text: serverAddress);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Server Address'),
        content: TextField(controller: controller, decoration: const InputDecoration(hintText: 'http://host:port')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, null), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (result != null && result.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('serverAddress', result);
      setState(() => serverAddress = result);
    }
  }

  Future<void> _setUpdateInterval(BuildContext ctx) async {
    final controller = TextEditingController(text: updateSeconds.toString());
    final result = await showDialog<String>(
      context: ctx,
      builder: (context) => AlertDialog(
        title: const Text('Update Interval (seconds)'),
        content: TextField(controller: controller, keyboardType: TextInputType.number),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, null), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (result != null) {
      final parsed = int.tryParse(result);
      if (parsed != null && parsed > 0) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('updateSeconds', parsed);
        setState(() {
          updateSeconds = parsed;
        });
        if (active) {
          _startTimer();
        }
      }
    }
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = lastSendSuccess ? Colors.green[200] : (active ? Colors.grey[300] : Colors.white);

    return Scaffold(
      appBar: AppBar(title: const Text('Phone GPS')),
      body: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text('User ID: $userId', style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 12),
            Row(children: [
              ElevatedButton(
                onPressed: _toggleActive,
                child: Text(active ? 'Active' : 'Standby'),
                style: ElevatedButton.styleFrom(backgroundColor: active ? Colors.red : Colors.blue),
              ),
              const SizedBox(width: 12),
              ElevatedButton(onPressed: _editServerAddress, child: Text(serverAddress)),
              const SizedBox(width: 12),
              ElevatedButton(onPressed: () => _setUpdateInterval(context), child: Text('Interval: ${updateSeconds}s')),
            ]),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: bgColor,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Latitude: ${lastPosition?.latitude ?? '-'}', style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 6),
                Text('Longitude: ${lastPosition?.longitude ?? '-'}', style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 6),
                Text('Last Send: ${lastSendSuccess ? 'Success' : (active ? 'Failed' : 'N/A')}', style: const TextStyle(fontSize: 14)),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              const Text('Recovery files: ', style: TextStyle(fontSize: 16)),
              Text('$recoveryCount', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(width: 10),
              ElevatedButton(onPressed: _sendRecoveryFiles, child: const Text('Retry now')),
            ]),
            const SizedBox(height: 12),
            const Text('Notes:', style: TextStyle(fontWeight: FontWeight.bold)),
            const Text('- Location updates when Active every configured seconds.'),
            const Text('- Failed sends are saved to recovery folder and retried when possible.'),
          ],
        ),
      ),
    );
  }
}
