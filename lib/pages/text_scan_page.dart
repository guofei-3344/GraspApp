import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 实时文字扫描页：摄像头画面持续识别文字/数字，扫到后点「使用这段文字」返回。
class TextScanPage extends StatefulWidget {
  final String title;
  const TextScanPage({super.key, this.title = '扫描识别文字'});

  @override
  State<TextScanPage> createState() => _TextScanPageState();
}

class _TextScanPageState extends State<TextScanPage> {
  CameraController? _cam;
  TextRecognizer? _rec;
  bool _busy = false;
  bool _init = false;
  String _live = '';
  String? _err;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() => _err = '没有可用的摄像头');
        return;
      }
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final ctrl = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      _rec = TextRecognizer(script: TextRecognitionScript.chinese);
      setState(() {
        _cam = ctrl;
        _init = true;
      });
      _timer = Timer.periodic(const Duration(milliseconds: 1200), (_) => _tick());
    } catch (e) {
      setState(() => _err = '相机启动失败：$e');
    }
  }

  Future<void> _tick() async {
    if (_busy || !mounted) return;
    final cam = _cam;
    final rec = _rec;
    if (cam == null || rec == null || !cam.value.isInitialized) return;
    if (cam.value.isTakingPicture) return;
    _busy = true;
    try {
      final shot = await cam.takePicture();
      final input = InputImage.fromFilePath(shot.path);
      final r = await rec.processImage(input);
      final t = r.text.trim();
      if (t.isNotEmpty && mounted) {
        setState(() => _live = t);
      }
      try {
        final f = File(shot.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    } catch (_) {
      // 忽略单帧失败，继续下一帧
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cam?.dispose();
    _rec?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
      ),
      body: _err != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_err!, style: const TextStyle(color: Colors.white)),
              ),
            )
          : !_init
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CameraPreview(_cam!),
                          IgnorePointer(
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 60),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.greenAccent, width: 3),
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Container(
                        width: double.infinity,
                        color: const Color(0xFF111111),
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          child: Text(
                            _live.isEmpty ? '把商品包装上的文字对准绿框…' : _live,
                            style: TextStyle(
                              color: _live.isEmpty ? Colors.white54 : Colors.white,
                              fontSize: 16,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white54),
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.close),
                                label: const Text('取消'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: _live.isEmpty
                                    ? null
                                    : () => Navigator.pop(context, _live),
                                icon: const Icon(Icons.check),
                                label: const Text('使用这段文字'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
