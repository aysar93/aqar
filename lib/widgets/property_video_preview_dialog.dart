import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Opens a compact RTL dialog to preview a local or remote property video
/// before publishing or replacing it.
Future<void> showPropertyVideoPreviewDialog(
  BuildContext context, {
  File? file,
  String? networkUrl,
  String title = 'معاينة فيديو العقار',
}) {
  assert(
    file != null || (networkUrl != null && networkUrl.trim().isNotEmpty),
    'Provide either a local file or a network video URL.',
  );
  return showDialog<void>(
    context: context,
    builder: (_) => _PropertyVideoPreviewDialog(
      file: file,
      networkUrl: networkUrl?.trim(),
      title: title,
    ),
  );
}

class _PropertyVideoPreviewDialog extends StatefulWidget {
  final File? file;
  final String? networkUrl;
  final String title;

  const _PropertyVideoPreviewDialog({
    required this.file,
    required this.networkUrl,
    required this.title,
  });

  @override
  State<_PropertyVideoPreviewDialog> createState() =>
      _PropertyVideoPreviewDialogState();
}

class _PropertyVideoPreviewDialogState
    extends State<_PropertyVideoPreviewDialog> {
  VideoPlayerController? _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final VideoPlayerController controller;
      if (widget.file != null) {
        controller = VideoPlayerController.file(widget.file!);
      } else {
        controller = VideoPlayerController.networkUrl(
          Uri.parse(widget.networkUrl!),
        );
      }
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تشغيل معاينة الفيديو';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    setState(() {
      if (c.value.isPlaying) {
        c.pause();
      } else {
        c.play();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    const gold = Color(0xFFC5A16B);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.play_circle_outline_rounded, color: gold),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.title,
                style: TextStyle(
                  color: fg,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.62,
          ),
          child: SingleChildScrollView(
            child: SizedBox(
              width: 300,
              child: AspectRatio(
                aspectRatio: (_controller?.value.isInitialized == true &&
                        _controller!.value.aspectRatio > 0)
                    ? _controller!.value.aspectRatio
                    : 9 / 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ColoredBox(
                    color: Colors.black,
                    child: _loading
                        ? const Center(
                            child: CircularProgressIndicator(color: gold),
                          )
                        : _error != null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _error!,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            color: Colors.white70),
                                      ),
                                      const SizedBox(height: 10),
                                      OutlinedButton.icon(
                                        onPressed: _init,
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: gold,
                                          side: const BorderSide(color: gold),
                                        ),
                                        icon: const Icon(Icons.refresh_rounded,
                                            size: 18),
                                        label: const Text('إعادة المحاولة'),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : GestureDetector(
                                onTap: _togglePlayPause,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    VideoPlayer(_controller!),
                                    AnimatedOpacity(
                                      opacity:
                                          _controller!.value.isPlaying ? 0 : 1,
                                      duration:
                                          const Duration(milliseconds: 180),
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: const BoxDecoration(
                                          color: Colors.black54,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: 40,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                  ),
                ),
              ),
            ),
          ),
        ),
        actions: [
          if (_controller != null && _controller!.value.isInitialized)
            TextButton.icon(
              onPressed: _togglePlayPause,
              icon: Icon(
                _controller!.value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                color: gold,
              ),
              label: Text(
                _controller!.value.isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                style: TextStyle(color: fg),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'إغلاق',
              style: TextStyle(color: gold, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
