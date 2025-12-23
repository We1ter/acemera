import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';
import 'package:intl/intl.dart';

class CameraScreen extends StatefulWidget {
  final String watermarkText;
  final bool showDate;
  final bool showLocation;

  const CameraScreen({
    super.key,
    required this.watermarkText,
    required this.showDate,
    required this.showLocation,
  });

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _controller;
  List<CameraDescription>? _cameras;
  bool _isCameraReady = false;
  bool _isTakingPicture = false;
  String? _lastImagePath;
  FlashMode _flashMode = FlashMode.off;
  bool _isFlashSupported = true;
  CameraLensDirection _lensDirection = CameraLensDirection.back;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      // 请求相机权限
      var status = await Permission.camera.request();
      if (!status.isGranted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('需要相机权限才能使用此功能')),
          );
          Navigator.pop(context);
        }
        return;
      }

      // 获取可用相机
      _cameras = await availableCameras();
      if (_cameras == null || _cameras!.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('未找到可用相机')),
          );
          Navigator.pop(context);
        }
        return;
      }

      // 找到指定方向的相机
      var camera = _cameras!.firstWhere(
        (c) => c.lensDirection == _lensDirection,
        orElse: () => _cameras!.first,
      );

      // 初始化相机控制器
      _controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
      );

      // 监听相机控制器状态
      _controller!.addListener(() {
        if (mounted) {
          setState(() {});
        }
      });

      // 初始化相机
      await _controller!.initialize();

      if (mounted && _controller!.value.isInitialized) {
        setState(() {
          _isCameraReady = true;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('相机初始化失败: ${e.toString()}')),
        );
        Navigator.pop(context);
      }
    }
  }

  Future<void> _toggleCamera() async {
    if (_cameras == null || _cameras!.length < 2) return;

    // 切换镜头方向
    _lensDirection = _lensDirection == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;

    // 释放当前相机
    await _controller?.dispose();

    // 重新初始化
    await _initializeCamera();
  }

  Future<void> _toggleFlash() async {
    if (_controller == null || !_controller!.value.isInitialized) return;

    final modes = [FlashMode.off, FlashMode.auto, FlashMode.always, FlashMode.torch];
    final currentIndex = modes.indexOf(_flashMode);
    final nextIndex = (currentIndex + 1) % modes.length;

    setState(() {
      _flashMode = modes[nextIndex];
    });

    try {
      await _controller!.setFlashMode(_flashMode);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('无法切换闪光灯: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _takePicture() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _isTakingPicture) {
      return;
    }

    setState(() {
      _isTakingPicture = true;
    });

    try {
      // 拍摄原始照片
      final XFile rawImage = await _controller!.takePicture();
      
      // 处理水印
      final String watermarkedPath = await _addWatermark(rawImage.path);

      setState(() {
        _lastImagePath = watermarkedPath;
        _isTakingPicture = false;
      });

      if (mounted) {
        // 显示预览
        await _showPreview(watermarkedPath);
      }
    } catch (e) {
      setState(() {
        _isTakingPicture = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('拍照失败: ${e.toString()}')),
        );
      }
    }
  }

  Future<String> _addWatermark(String imagePath) async {
    final File imageFile = File(imagePath);
    final Uint8List imageBytes = await imageFile.readAsBytes();

    // 使用 Flutter 的 Image 来处理水印
    final codec = await ui.instantiateImageCodec(imageBytes);
    final frameInfo = await codec.getNextFrame();
    final image = frameInfo.image;

    // 创建画布
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint();

    // 绘制原始图像
    canvas.drawImage(image, Offset.zero, paint);

    // 计算水印位置和样式
    final width = image.width;
    final height = image.height;

    // 水印背景
    final watermarkHeight = widget.showDate && widget.showLocation ? 120 : 80;
    final watermarkBg = Paint()
      ..color = Colors.black.withOpacity(0.6)
      ..style = PaintingStyle.fill;

    canvas.drawRect(
      Rect.fromLTWH(20, height - watermarkHeight - 20, width - 40, watermarkHeight.toDouble()),
      watermarkBg,
    );

    // 绘制水印文字
    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
    );

    // 主水印文字
    textPainter.text = TextSpan(
      text: widget.watermarkText,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 24,
        fontWeight: FontWeight.bold,
        fontFamily: 'Arial',
      ),
    );
    textPainter.layout();
    textPainter.paint(canvas, Offset(30, height - watermarkHeight - 10));

    // 日期时间
    if (widget.showDate) {
      final dateTime = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
      textPainter.text = TextSpan(
        text: dateTime,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 14,
          fontFamily: 'Arial',
        ),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(30, height - watermarkHeight + 30));
    }

    // 位置信息
    if (widget.showLocation) {
      textPainter.text = const TextSpan(
        text: '📍 22.3193° N, 114.1694° E',
        style: TextStyle(
          color: Colors.white70,
          fontSize: 12,
          fontFamily: 'Arial',
        ),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(30, height - watermarkHeight + 55));
    }

    // 完成绘制并保存
    final picture = recorder.endRecording();
    final img = await picture.toImage(width, height);
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    final Uint8List pngBytes = byteData!.buffer.asUint8List();

    // 保存到新文件
    final Directory extDir = await getApplicationDocumentsDirectory();
    final String fileName = 'watermark_${DateTime.now().millisecondsSinceEpoch}.png';
    final String newPath = path.join(extDir.path, fileName);
    
    final File newFile = File(newPath);
    await newFile.writeAsBytes(pngBytes);

    return newPath;
  }

  Future<void> _showPreview(String imagePath) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('照片预览'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 250,
                  height: 300,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Image.file(
                    File(imagePath),
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '已保存到相册',
                  style: TextStyle(
                    color: Colors.green[700],
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('继续拍照'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.pop(context);
              },
              child: const Text('返回主页'),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isCameraReady || _controller == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('相机初始化中...'),
          backgroundColor: Colors.black,
        ),
        body: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('正在初始化相机，请稍候...'),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 相机预览
          SizedBox.expand(
            child: CameraPreview(_controller!),
          ),

          // 水印叠加预览
          Positioned(
            bottom: 120,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.watermarkText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (widget.showDate) ...[
                    const SizedBox(height: 4),
                    Text(
                      DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (widget.showLocation) ...[
                    const SizedBox(height: 2),
                    const Text(
                      '📍 22.3193° N, 114.1694° E',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // 顶部控制栏
          Positioned(
            top: 40,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // 返回按钮
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.5),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),

                  // 闪光灯控制
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.5),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: Icon(
                        _getFlashIcon(),
                        color: Colors.white,
                      ),
                      onPressed: _toggleFlash,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 底部控制栏
          Positioned(
            bottom: 30,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // 切换相机按钮
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.5),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.cameraswitch, color: Colors.white, size: 28),
                      onPressed: _toggleCamera,
                    ),
                  ),

                  // 拍照按钮
                  GestureDetector(
                    onTap: _isTakingPicture ? null : _takePicture,
                    child: Container(
                      width: 70,
                      height: 70,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        color: _isTakingPicture ? Colors.grey : Colors.white,
                      ),
                      child: _isTakingPicture
                          ? const Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                                ),
                              ),
                            )
                          : const Icon(Icons.camera_alt, color: Colors.black, size: 30),
                    ),
                  ),

                  // 占位按钮（保持对称）
                  Container(
                    width: 48,
                    height: 48,
                  ),
                ],
              ),
            ),
          ),

          // 拍照提示
          if (_isTakingPicture)
            Container(
              color: Colors.black.withOpacity(0.7),
              child: const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                    SizedBox(height: 16),
                    Text(
                      '正在处理水印...',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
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

  IconData _getFlashIcon() {
    switch (_flashMode) {
      case FlashMode.off:
        return Icons.flash_off;
      case FlashMode.auto:
        return Icons.flash_auto;
      case FlashMode.always:
        return Icons.flash_on;
      case FlashMode.torch:
        return Icons.highlight;
      default:
        return Icons.flash_off;
    }
  }
}