import 'package:flutter/material.dart';

/// Stable, focus-preserving RTL search bar widget with optional external
/// [FocusNode], clear button, and Light/Dark theme support.
class SearchBarWidget extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback? onClear;

  const SearchBarWidget({
    super.key,
    required this.controller,
    this.focusNode,
    required this.hintText,
    required this.onChanged,
    this.onClear,
  });

  @override
  State<SearchBarWidget> createState() => _SearchBarWidgetState();
}

class _SearchBarWidgetState extends State<SearchBarWidget> {
  FocusNode? _internalFocusNode;
  bool _hasText = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.isNotEmpty;
    widget.controller.addListener(_syncHasText);
  }

  @override
  void didUpdateWidget(covariant SearchBarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncHasText);
      widget.controller.addListener(_syncHasText);
      _hasText = widget.controller.text.isNotEmpty;
    }
  }

  void _syncHasText() {
    final next = widget.controller.text.isNotEmpty;
    if (next != _hasText && mounted) {
      setState(() => _hasText = next);
    }
  }

  void _handleClear() {
    widget.controller.clear();
    widget.onChanged('');
    widget.onClear?.call();
    _effectiveFocusNode.requestFocus();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncHasText);
    _internalFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = isDark ? Colors.white : const Color(0xFF0F172A);
    final iconColor = onSurface.withValues(alpha: 0.55);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: TextField(
        controller: widget.controller,
        focusNode: _effectiveFocusNode,
        onChanged: widget.onChanged,
        textInputAction: TextInputAction.search,
        style: TextStyle(color: onSurface),
        decoration: InputDecoration(
          hintText: widget.hintText,
          hintStyle: TextStyle(color: onSurface.withValues(alpha: 0.55)),
          prefixIcon: Icon(Icons.search_rounded, color: iconColor),
          suffixIcon: _hasText
              ? IconButton(
                  onPressed: _handleClear,
                  tooltip: 'مسح البحث',
                  icon: Icon(Icons.clear_rounded, color: iconColor, size: 20),
                )
              : null,
          filled: true,
          fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide(
              color: onSurface.withValues(alpha: isDark ? 0.08 : 0.10),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide(
              color: onSurface.withValues(alpha: isDark ? 0.08 : 0.10),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: const BorderSide(
              color: Color(0xFFC5A16B),
              width: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}
