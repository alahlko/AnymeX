import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex_extension_runtime_bridge/anymex_extension_runtime_bridge.dart';
import 'package:flutter/material.dart';

/// Browser page renderer using the existing shared page model and headers.
/// Flutter's browser image provider handles HTTPS, CORS and image decoding;
/// native FFI tile decoding remains selected on the native platforms.
class SubsamplingImageProvider extends StatefulWidget {
  final PageUrl page;
  final BoxFit fit;
  final Alignment alignment;
  final bool cropBorders;
  final bool isContinuousMode;
  final Widget? placeholder;
  final Function(double width, double height)? onImageLoaded;
  final double? width;
  final double? height;
  final Future<dynamic>? upscaledFileFuture;

  const SubsamplingImageProvider({
    super.key,
    required this.page,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    required this.cropBorders,
    this.isContinuousMode = false,
    this.placeholder,
    this.onImageLoaded,
    this.width,
    this.height,
    this.upscaledFileFuture,
  });

  static dynamic getCachedFile(String url) => null;
  static void cacheResolvedFile(String url, dynamic file) {}

  @override
  State<SubsamplingImageProvider> createState() =>
      _SubsamplingImageProviderWebState();
}

class _SubsamplingImageProviderWebState extends State<SubsamplingImageProvider> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  String? _reportedUrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  @override
  void didUpdateWidget(covariant SubsamplingImageProvider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.url != widget.page.url ||
        oldWidget.page.headers != widget.page.headers) {
      _reportedUrl = null;
      _resolveImage();
    }
  }

  void _resolveImage() {
    if (!widget.page.url.startsWith('http')) return;
    final stream = NetworkImage(
      widget.page.url,
      headers: widget.page.headers,
    ).resolve(createLocalImageConfiguration(context));
    if (identical(_stream, stream)) return;
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = stream;
    _listener = ImageStreamListener((info, _) {
      if (!mounted || _reportedUrl == widget.page.url) return;
      _reportedUrl = widget.page.url;
      widget.onImageLoaded?.call(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
    });
    stream.addListener(_listener!);
  }

  @override
  void dispose() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.page.url;
    if (!url.startsWith('http')) {
      return widget.placeholder ?? _error(context);
    }
    return Image.network(
      url,
      headers: widget.page.headers,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      frameBuilder: (context, child, frame, wasSyncLoaded) {
        if (wasSyncLoaded || frame != null) return child;
        return widget.placeholder ?? const SizedBox.shrink();
      },
      errorBuilder: (context, error, stackTrace) => _error(context),
    );
  }

  Widget _error(BuildContext context) => Center(
        child: Text(
          context.l10n.failedToLoadPage,
          textAlign: TextAlign.center,
        ),
      );
}
