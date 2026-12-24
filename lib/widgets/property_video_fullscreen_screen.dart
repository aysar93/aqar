import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

/// Opens a dedicated full-screen RTL property video viewer with complete
/// playback controls, SafeArea compliance, original aspect ratio preservation,
/// loading/error handling, and strict cleanup on close.
Future<void> openPropertyVideoFullScreen(
  BuildContext context, {
  required String videoUrl,
  String? title,
}) async {
  final trimmed = videoUrl.trim();
  if (trimmed.isEmpty) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PropertyVideoFullScreen(
        videoUrl: trimmed,
        title: title,
      ),
    ),
  );
}

class PropertyVideoFullScreen extends StatefulWidget {
  final String videoUrl;
  final String? title;

  const PropertyVideoFullScreen({
    super.key,
    required this.videoUrl,
    this.title,
  });

  @override
  State<PropertyVideoFullScreen> createState() =>
      _PropertyVideoFullScreenState();
}

class _PropertyVideoFullScreenState extends State<PropertyVideoFullScreen>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _loading = true;
  String? _error;
  bool _isMuted = false;
  bool _isLandscape = false;
  bool _showControls = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initVideo();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      if (_controller?.value.isPlaying ?? false) {
        _controller?.pause();
        if (mounted) setState(() => _showControls = true);
      }
    }
  }

  Future<void> _initVideo() async {
    final old = _controller;
    _controller = null;
    old?.removeListener(_onControllerTick);
    await old?.dispose();

    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final uri = Uri.tryParse(widget.videoUrl);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
        throw const FormatException('رابط الفيديو غير صالح');
      }
      final controller = VideoPlayerController.networkUrl(uri);
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(_isMuted ? 0 : 1);
      controller.addListener(_onControllerTick);
      if (!mounted) {
        controller.removeListener(_onControllerTick);
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
        _showControls = true;
      });
      await controller.play();
      _scheduleHideControls();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تشغيل فيديو العقار. تحقق من الاتصال بالإنترنت وحاول مجدداً.';
      });
    }
  }

  void _onControllerTick() {
    if (!mounted) return;
    setState(() {});
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    if (!(_controller?.value.isPlaying ?? false)) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      c.pause();
      _hideTimer?.cancel();
      setState(() => _showControls = true);
    } else {
      if (c.value.position >= c.value.duration &&
          c.value.duration > Duration.zero) {
        c.seekTo(Duration.zero);
      }
      c.play();
      setState(() => _showControls = true);
      _scheduleHideControls();
    }
  }

  void _toggleMute() {
    final c = _controller;
    setState(() => _isMuted = !_isMuted);
    c?.setVolume(_isMuted ? 0 : 1);
    _scheduleHideControls();
  }

  Future<void> _toggleOrientation() async {
    final nextLandscape = !_isLandscape;
    setState(() => _isLandscape = nextLandscape);
    if (nextLandscape) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
    _scheduleHideControls();
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$mins:$secs';
    }
    return '$mins:$secs';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    final c = _controller;
    _controller = null;
    if (c != null) {
      c.removeListener(_onControllerTick);
      c.pause();
      c.dispose();
    }
    if (_isLandscape) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFC5A16B);
    final c = _controller;
    final initialized = c != null && c.value.isInitialized;
    final rawRatio = initialized ? c.value.aspectRatio : (16 / 9);
    final safeRatio = (rawRatio.isFinite && rawRatio > 0) ? rawRatio : (16 / 9);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Main video surface (clean, zero card overlays)
              if (_loading)
                const Center(
                  child: CircularProgressIndicator(color: gold),
                )
              else if (_error != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_off_outlined,
                          color: Colors.white54,
                          size: 52,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: _initVideo,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: gold,
                            side: const BorderSide(color: gold),
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleControls,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: safeRatio,
                      child: VideoPlayer(c!),
                    ),
                  ),
                ),

              // Top close bar
              AnimatedOpacity(
                opacity: _showControls || _loading || _error != null ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black54, Colors.transparent],
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          tooltip: 'إغلاق والعودة للعقار',
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black45,
                          ),
                        ),
                        if (widget.title != null &&
                            widget.title!.trim().isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.title!.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // Center play/pause overlay button
              if (initialized)
                IgnorePointer(
                  ignoring: !_showControls,
                  child: AnimatedOpacity(
                    opacity: _showControls || !c.value.isPlaying ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Center(
                      child: IconButton(
                        onPressed: _togglePlayPause,
                        iconSize: 42,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          padding: const EdgeInsets.all(14),
                        ),
                        icon: Icon(
                          c.value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),

              // Bottom playback control bar
              if (initialized)
                IgnorePointer(
                  ignoring: !_showControls,
                  child: AnimatedOpacity(
                    opacity: _showControls ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Colors.black87, Colors.transparent],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VideoProgressIndicator(
                              c,
                              allowScrubbing: true,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              colors: const VideoProgressColors(
                                playedColor: gold,
                                bufferedColor: Colors.white38,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: _togglePlayPause,
                                  tooltip: c.value.isPlaying ? 'إيقاف' : 'تشغيل',
                                  icon: Icon(
                                    c.value.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  '${_formatDuration(c.value.position)} / ${_formatDuration(c.value.duration)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  onPressed: _toggleMute,
                                  tooltip:
                                      _isMuted ? 'إلغاء الكتم' : 'كتم الصوت',
                                  icon: Icon(
                                    _isMuted
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                                IconButton(
                                  onPressed: _toggleOrientation,
                                  tooltip: _isLandscape
                                      ? 'الوضع العمودي'
                                      : 'ملء الشاشة بالعرض',
                                  icon: Icon(
                                    _isLandscape
                                        ? Icons.fullscreen_exit_rounded
                                        : Icons.fullscreen_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
