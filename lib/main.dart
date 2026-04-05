import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

// -------------------------------------------------------
// 2.1 Generarea unei Chei AES
// -------------------------------------------------------
final key = enc.Key.fromUtf8('16byteslongkey!!');
final iv = enc.IV.fromLength(16);
final encrypter = enc.Encrypter(enc.AES(key));

Future<File?> pickImage(ImageSource source) async {
  final picker = ImagePicker();
  final pickedFile = await picker.pickImage(source: source);
  return pickedFile != null ? File(pickedFile.path) : null;
}

File? imageFile;

void getImageFromGallery() async {
  imageFile = await pickImage(ImageSource.gallery);
}

void getImageFromCamera() async {
  imageFile = await pickImage(ImageSource.camera);
}

final FlutterSoundRecorder recorder = FlutterSoundRecorder();

Future<String> startRecording() async {
  Directory directory = await getApplicationDocumentsDirectory();
  String filePath = "${directory.path}/audio.aac";
  await recorder.startRecorder(toFile: filePath);
  return filePath;
}

Future<void> stopRecording() async {
  await recorder.stopRecorder();
}

String encryptFile(File file) {
  final bytes = file.readAsBytesSync();
  final encrypted = encrypter.encryptBytes(bytes, iv: iv);
  return base64.encode(encrypted.bytes);
}

Uint8List decryptFile(String encryptedData) {
  final encryptedBytes = base64.decode(encryptedData);
  final decrypted = encrypter.decryptBytes(enc.Encrypted(encryptedBytes), iv: iv);
  return Uint8List.fromList(decrypted);
}

Future<void> saveEncryptedFile(String encryptedData, String fileName) async {
  final directory = await getApplicationDocumentsDirectory();
  final file = File("${directory.path}/$fileName.enc");
  await file.writeAsString(encryptedData);
}

Future<String?> loadEncryptedFile(String fileName) async {
  final directory = await getApplicationDocumentsDirectory();
  final file = File("${directory.path}/$fileName.enc");
  return await file.exists() ? await file.readAsString() : null;
}

List<CameraDescription> cameras = [];

Future<void> _initializeSampleImages() async {
  final directory = await getApplicationDocumentsDirectory();
  final catEncFile = File('${directory.path}/img_cat_sample.enc');
  if (await catEncFile.exists()) return;
  try {
    final byteData = await rootBundle.load('lib/images/cat.png');
    final bytes = byteData.buffer.asUint8List();
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}/cat_init.png');
    await tempFile.writeAsBytes(bytes);
    final encryptedData = encryptFile(tempFile);
    await saveEncryptedFile(encryptedData, 'img_cat_sample');
    await tempFile.delete();
  } catch (e) {
    debugPrint('Nu s-a putut initializa imaginea cat: $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  cameras = await availableCameras();
  await _initializeSampleImages();
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'eSanatate Lab4',
      debugShowCheckedModeBanner: false,
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('eSanatate - Lab 4')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CameraPage()),
              ),
              child: const Text('Camera & Detectare Obiecte'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AudioPage()),
              ),
              child: const Text('Inregistrare Audio'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const GalleryPage()),
              ),
              child: const Text('Fisiere Criptate'),
            ),
          ],
        ),
      ),
    );
  }
}

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  CameraController? _controller;
  String? _detectedObject;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    await Permission.camera.request();
    cameras = await availableCameras();
    if (cameras.isEmpty) {
      if (mounted) setState(() => _isInitialized = true);
      return;
    }
    try {
      _controller = CameraController(
        cameras.first,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await _controller!.initialize();
    } catch (e) {
      debugPrint('Camera init error: $e');
    }
    if (mounted) setState(() => _isInitialized = true);
  }

  Future<void> identifyObject(InputImage image) async {
    final options = ImageLabelerOptions(confidenceThreshold: 0.5);
    final imageLabeler = ImageLabeler(options: options);
    final labels = await imageLabeler.processImage(image);
    for (var label in labels) {
      debugPrint('Obiect detectat: ${label.label}');
    }
    if (mounted && labels.isNotEmpty) {
      setState(() => _detectedObject =
          labels.map((l) => '${l.label} (${(l.confidence * 100).toStringAsFixed(0)}%)').join(', '));
    }
    await imageLabeler.close();
  }

  Future<void> _takePictureAndDetect() async {
    if (_controller == null || !_isInitialized) return;
    try {
      final photo = await _controller!.takePicture();
      setState(() => imageFile = File(photo.path));
      await identifyObject(InputImage.fromFilePath(photo.path));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Eroare captura: $e')),
        );
      }
    }
  }

  Future<void> _pickFromGallery() async {
    imageFile = await pickImage(ImageSource.gallery);
    if (imageFile != null) {
      setState(() {});
      await identifyObject(InputImage.fromFilePath(imageFile!.path));
    }
  }

  Future<void> _saveImageEncrypted() async {
    if (imageFile == null) return;
    try {
      final encryptedData = encryptFile(imageFile!);
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      await saveEncryptedFile(encryptedData, 'img_$timestamp');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Imagine salvata criptat!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Eroare salvare: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detectare Obiecte')),
      body: Column(
        children: [
          Expanded(
            child: !_isInitialized
                ? const Center(child: CircularProgressIndicator())
                : _controller != null
                    ? CameraPreview(_controller!)
                    : const Center(child: Text('Camera indisponibila')),
          ),
          Text(_detectedObject ?? 'Niciun obiect detectat'),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ElevatedButton(
                onPressed: _takePictureAndDetect,
                child: const Text('Captura'),
              ),
              ElevatedButton(
                onPressed: _pickFromGallery,
                child: const Text('Galerie'),
              ),
              ElevatedButton(
                onPressed: _saveImageEncrypted,
                child: const Text('Salveaza Criptat'),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class AudioPage extends StatefulWidget {
  const AudioPage({super.key});

  @override
  State<AudioPage> createState() => _AudioPageState();
}

class _AudioPageState extends State<AudioPage> {
  bool _isRecording = false;
  String? _recordedFilePath;

  @override
  void initState() {
    super.initState();
    _initRecorder();
  }

  Future<void> _initRecorder() async {
    await Permission.microphone.request();
    await recorder.openRecorder();
  }

  @override
  void dispose() {
    recorder.closeRecorder();
    super.dispose();
  }

  Future<void> _startRecording() async {
    _recordedFilePath = await startRecording();
    setState(() => _isRecording = true);
  }

  Future<void> _stopRecording() async {
    await stopRecording();
    setState(() => _isRecording = false);
  }

  Future<void> _saveAudioEncrypted() async {
    if (_recordedFilePath == null) return;
    try {
      final file = File(_recordedFilePath!);
      if (!await file.exists()) return;
      final encryptedData = encryptFile(file);
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      await saveEncryptedFile(encryptedData, 'audio_$timestamp');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Audio salvat criptat!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Eroare salvare audio: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inregistrare Audio')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _isRecording ? Icons.mic : Icons.mic_none,
              size: 80,
              color: _isRecording ? Colors.red : Colors.grey,
            ),
            const SizedBox(height: 32),
            if (!_isRecording)
              ElevatedButton(
                onPressed: _startRecording,
                child: const Text('Incepe Inregistrarea'),
              ),
            if (_isRecording)
              ElevatedButton(
                onPressed: _stopRecording,
                child: const Text('Opreste Inregistrarea'),
              ),
            if (_recordedFilePath != null && !_isRecording) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _saveAudioEncrypted,
                child: const Text('Salveaza Criptat'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  List<FileSystemEntity> _files = [];
  bool _isLoading = true;
  FlutterSoundPlayer? _player;

  @override
  void initState() {
    super.initState();
    _player = FlutterSoundPlayer();
    _player!.openPlayer();
    _loadFiles();
  }

  @override
  void dispose() {
    _player?.closePlayer();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    setState(() => _isLoading = true);
    final directory = await getApplicationDocumentsDirectory();
    final all = directory
        .listSync()
        .where((f) => f.path.endsWith('.enc'))
        .toList();
    setState(() {
      _files = all;
      _isLoading = false;
    });
  }

  Future<void> _previewFile(FileSystemEntity file) async {
    final name = file.path.split('/').last.replaceAll('.enc', '');
    final String encryptedData;
    try {
      encryptedData = await File(file.path).readAsString();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Eroare citire: $e')),
        );
      }
      return;
    }
    final Uint8List bytes;
    try {
      bytes = decryptFile(encryptedData);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Eroare decriptare: $e')),
        );
      }
      return;
    }
    if (!mounted) return;
    if (name.startsWith('img_')) {
      showDialog(
        context: context,
        builder: (ctx) {
          String? mlResult;
          return StatefulBuilder(
            builder: (ctx, setDialogState) => Dialog(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.memory(bytes, fit: BoxFit.contain),
                  if (mlResult != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Text(
                        'Obiecte: $mlResult',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () async {
                          setDialogState(() => mlResult = 'Se analizeaza...');
                          try {
                            final tempDir = await getTemporaryDirectory();
                            final tempFile = File('${tempDir.path}/ml_preview.jpg');
                            await tempFile.writeAsBytes(bytes);
                            final options = ImageLabelerOptions(confidenceThreshold: 0.5);
                            final labeler = ImageLabeler(options: options);
                            final labels = await labeler.processImage(
                              InputImage.fromFilePath(tempFile.path),
                            );
                            await labeler.close();
                            await tempFile.delete();
                            setDialogState(() {
                              mlResult = labels.isEmpty
                                  ? 'Niciun obiect identificat'
                                  : labels
                                      .map((l) =>
                                          '${l.label} (${(l.confidence * 100).toStringAsFixed(0)}%)')
                                      .join(', ');
                            });
                          } catch (e) {
                            setDialogState(() => mlResult = 'Eroare ML: $e');
                          }
                        },
                        child: const Text('Identificare ML'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Inchide'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    } else {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/$name.aac');
      await tempFile.writeAsBytes(bytes);
      await _player!.startPlayer(fromURI: tempFile.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Se reda audio...')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fisiere Criptate'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadFiles),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _files.isEmpty
              ? const Center(child: Text('Niciun fisier criptat salvat'))
              : ListView.builder(
                  itemCount: _files.length,
                  itemBuilder: (_, i) {
                    final name = _files[i]
                        .path
                        .split('/')
                        .last
                        .replaceAll('.enc', '');
                    return ListTile(
                      leading: Icon(
                        name.startsWith('img_')
                            ? Icons.image
                            : Icons.audio_file,
                      ),
                      title: Text(name),
                      trailing: const Icon(Icons.lock),
                      onTap: () => _previewFile(_files[i]),
                    );
                  },
                ),
    );
  }
}