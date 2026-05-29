import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import 'ui/camera_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  List<CameraDescription> cameras = const [];
  try {
    cameras = await availableCameras();
  } catch (_) {
    cameras = const [];
  }
  runApp(FaceIdApp(cameras: cameras));
}

class FaceIdApp extends StatelessWidget {
  const FaceIdApp({super.key, required this.cameras});

  final List<CameraDescription> cameras;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Face ID',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      home: cameras.isEmpty
          ? const _NoCameraScreen()
          : CameraScreen(cameras: cameras),
    );
  }
}

class _NoCameraScreen extends StatelessWidget {
  const _NoCameraScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No camera available. Run on a physical device with a camera.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
