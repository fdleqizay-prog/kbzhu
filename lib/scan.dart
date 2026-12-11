// Сканер штрихкода (Android). Возвращает цифры штрихкода или null.
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final ctl = MobileScannerController(
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE],
  );
  bool done = false;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Наведите на штрихкод'),
          actions: [
            IconButton(tooltip: 'Фонарик', icon: const Icon(Icons.flashlight_on_outlined), onPressed: () => ctl.toggleTorch()),
          ],
        ),
        body: Stack(children: [
          MobileScanner(
            controller: ctl,
            errorBuilder: (c, e, child) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Нет доступа к камере. Разрешите приложению КБЖУfidle камеру в настройках телефона.',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
              ),
            ),
            onDetect: (cap) {
              if (done || cap.barcodes.isEmpty) return;
              final v = cap.barcodes.first.rawValue ?? '';
              final digits = v.replaceAll(RegExp(r'\D'), '');
              if (digits.length < 6) return;
              done = true;
              Navigator.pop(context, digits);
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 270, height: 150,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70, width: 2),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          ),
        ]),
      );
}
