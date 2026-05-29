import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../models/recognized_face.dart';
import '../models/registered_face.dart';
import '../services/face_database.dart';
import '../services/face_detector_service.dart';
import '../services/face_recognition_service.dart';
import 'face_painter.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.cameras});

  final List<CameraDescription> cameras;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver {
  final _detector = FaceDetectorService();
  final _recognizer = FaceRecognitionService();
  final _database = FaceDatabase();
  final _picker = ImagePicker();

  CameraController? _controller;
  CameraDescription? _camera;
  Future<void>? _initFuture;

  bool _busy = false;
  Future<void> _cameraOp = Future<void>.value();
  String? _status;

  CameraImage? _latestFrame;
  List<RecognizedFace> _faces = const [];
  Size _imageSize = Size.zero;
  int _rotationDegrees = 0;

  bool get _isFront => _camera?.lensDirection == CameraLensDirection.front;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera = _pickCamera();
    _initFuture = _setup();
  }

  CameraDescription _pickCamera() {
    return widget.cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => widget.cameras.first,
    );
  }

  Future<void> _setup() async {
    await _recognizer.load().catchError((e) {
      // Recognition is optional — detection still works without the model.
      _status = 'Model not loaded: add assets/models/mobilefacenet.tflite';
    });
    await _startCamera(_camera!);
  }

  // Serialises all camera start/stop work so a stop (e.g. from the photo
  // picker backgrounding the app) always finishes before the next start,
  // avoiding "camera already in use" races.
  Future<void> _enqueue(Future<void> Function() op) {
    final next = _cameraOp.then((_) => op()).catchError((_) {});
    _cameraOp = next;
    return next;
  }

  Future<void> _startCamera(CameraDescription camera) =>
      _enqueue(() => _doStart(camera));

  Future<void> _stopCamera() => _enqueue(_doStop);

  Future<void> _doStart(CameraDescription camera) async {
    if (_controller != null) return;
    final controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup:
          Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );
    _camera = camera;
    _rotationDegrees = camera.sensorOrientation;

    try {
      await controller.initialize();
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      await controller.startImageStream(_processFrame);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      setState(() {});
    } catch (e) {
      await controller.dispose();
      if (mounted) setState(() => _status = 'Camera error: $e');
    }
  }

  Future<void> _doStop() async {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    if (controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
    await controller.dispose();
  }

  Future<void> _processFrame(CameraImage image) async {
    if (_busy || !mounted) return;
    _busy = true;
    _latestFrame = image;
    try {
      final faces = await _detector.detect(
        image,
        _camera!,
        DeviceOrientation.portraitUp,
      );

      final results = <RecognizedFace>[];
      for (final face in faces) {
        var id = Identification.unknown(double.infinity);
        if (_recognizer.isReady && !_database.isEmpty) {
          final embedding =
              _recognizer.embedFace(image, face.boundingBox, _rotationDegrees);
          if (embedding != null) id = _database.identify(embedding);
        }
        results.add(RecognizedFace(
          boundingBox: face.boundingBox,
          identification: id,
        ));
      }

      if (mounted) {
        setState(() {
          _faces = results;
          _imageSize = _uprightSize(image);
        });
      }
    } catch (_) {
      // Drop the frame; the next one will retry.
    } finally {
      _busy = false;
    }
  }

  Size _uprightSize(CameraImage image) {
    final swap = _rotationDegrees == 90 || _rotationDegrees == 270;
    return swap
        ? Size(image.height.toDouble(), image.width.toDouble())
        : Size(image.width.toDouble(), image.height.toDouble());
  }

  Future<void> _registerLargestFace() async {
    final frame = _latestFrame;
    if (frame == null || _faces.isEmpty) {
      _snack('No face detected — point the camera at a face.');
      return;
    }
    if (!_recognizer.isReady) {
      _snack('Recognition model not loaded.');
      return;
    }

    final largest = _faces.reduce((a, b) =>
        a.boundingBox.width * a.boundingBox.height >=
                b.boundingBox.width * b.boundingBox.height
            ? a
            : b);

    final name = await _promptForName();
    if (name == null || name.trim().isEmpty) return;

    final embedding = _recognizer.embedFace(
      frame,
      largest.boundingBox,
      _rotationDegrees,
    );
    if (embedding == null) {
      _snack('Could not read that face. Try again.');
      return;
    }
    _database.register(name.trim(), embedding);
    _snack('Registered "${name.trim()}"');
    setState(() {});
  }

  Future<void> _registerFromGallery() async {
    if (!_recognizer.isReady) {
      _snack('Recognition model not loaded.');
      return;
    }

    try {
      final XFile? picked =
          await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;

      final faces = await _detector.detectFromFile(picked.path);
      if (faces.isEmpty) {
        _snack('No face found in that photo.');
        return;
      }

      final bytes = await File(picked.path).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        _snack('Could not read that image.');
        return;
      }
      // Apply EXIF rotation so coordinates match ML Kit's bounding boxes.
      final upright = img.bakeOrientation(decoded);

      final largest = faces.reduce((a, b) =>
          a.boundingBox.width * a.boundingBox.height >=
                  b.boundingBox.width * b.boundingBox.height
              ? a
              : b);

      final name = await _promptForName();
      if (name == null || name.trim().isEmpty) return;

      final embedding = _recognizer.embedFromImage(upright, largest.boundingBox);
      if (embedding == null) {
        _snack('Could not read that face.');
        return;
      }
      _database.register(name.trim(), embedding);
      _snack('Registered "${name.trim()}" from photo');
      setState(() {});
    } finally {
      // The picker backgrounds the app, which disposes the camera. Make sure it
      // comes back even if the lifecycle resume event was missed. _doStart
      // no-ops if a controller is already live, so this is safe to always call.
      if (mounted) await _startCamera(_camera!);
    }
  }

  Future<String?> _promptForName() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Register face'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showGallery() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final faces = _database.faces;
        if (faces.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No faces registered yet.'),
          );
        }
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final f in faces)
                ListTile(
                  leading: const Icon(Icons.person),
                  title: Text(f.name),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      _database.remove(f.name);
                      Navigator.pop(ctx);
                      setState(() {});
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _switchCamera() async {
    if (widget.cameras.length < 2) return;
    final next = widget.cameras.firstWhere(
      (c) => c.lensDirection != _camera!.lensDirection,
      orElse: () => _camera!,
    );
    await _stopCamera();
    await _startCamera(next);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopCamera();
    } else if (state == AppLifecycleState.resumed) {
      _startCamera(_camera!);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopCamera();
    _detector.dispose();
    _recognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Face ID'),
        actions: [
          IconButton(
            tooltip: 'Register from photo',
            onPressed: _registerFromGallery,
            icon: const Icon(Icons.add_photo_alternate_outlined),
          ),
          IconButton(
            tooltip: 'Registered faces',
            onPressed: _showGallery,
            icon: Badge(
              isLabelVisible: !_database.isEmpty,
              label: Text('${_database.faces.length}'),
              child: const Icon(Icons.people_alt_outlined),
            ),
          ),
          if (widget.cameras.length > 1)
            IconButton(
              tooltip: 'Switch camera',
              onPressed: _switchCamera,
              icon: const Icon(Icons.cameraswitch_outlined),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _registerLargestFace,
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Register'),
      ),
      body: FutureBuilder<void>(
        future: _initFuture,
        builder: (context, snapshot) {
          final controller = _controller;
          if (snapshot.connectionState != ConnectionState.done ||
              controller == null ||
              !controller.value.isInitialized) {
            return const Center(child: CircularProgressIndicator());
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              CameraPreview(controller),
              CustomPaint(
                painter: FacePainter(
                  faces: _faces,
                  imageSize: _imageSize,
                  mirror: _isFront,
                ),
              ),
              if (_status != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      _status!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
