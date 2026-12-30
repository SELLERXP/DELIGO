import 'package:flutter/material.dart';

/// Independent controller for the manager navigation. It does not share the
/// controller used by the content area or the mobile drawer.
class DeligoAdminMenuScroll extends StatefulWidget {
  const DeligoAdminMenuScroll({super.key, required this.language, required this.items});
  final int language;
  final List<Widget> items;

  @override
  State<DeligoAdminMenuScroll> createState() => _DeligoAdminMenuScrollState();
}

class _DeligoAdminMenuScrollState extends State<DeligoAdminMenuScroll> {
  final _controller = ScrollController();

  String tr(String ar, String fr, String en) =>
      [ar, fr, en][widget.language.clamp(0, 2).toInt()];

  void _step(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target = (position.pixels + direction * position.viewportDimension * .75)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    // Direct movement also works when browser pointer scrolling is unavailable.
    _controller.jumpTo(target);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const thumb = Color(0xFF68E1BA);
    return Column(
      children: [
        Expanded(
          child: ScrollbarTheme(
            data: const ScrollbarThemeData(
              thumbColor: WidgetStatePropertyAll(thumb),
              trackColor: WidgetStatePropertyAll(Color(0xFF293F3A)),
              trackBorderColor: WidgetStatePropertyAll(Color(0xFF405C53)),
            ),
            child: Scrollbar(
              controller: _controller,
              thumbVisibility: true,
              trackVisibility: true,
              interactive: true,
              thickness: 12,
              radius: const Radius.circular(7),
              scrollbarOrientation: ScrollbarOrientation.left,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: ListView(
                  controller: _controller,
                  primary: false,
                  padding: const EdgeInsets.only(left: 18, right: 2),
                  physics: const ClampingScrollPhysics(),
                  children: widget.items,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: thumb,
                  side: const BorderSide(color: Color(0xFF405C53)),
                  minimumSize: const Size(0, 48),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => _step(-1),
                child: Tooltip(
                  message: tr('أعلى القائمة', 'Monter', 'Scroll up'),
                  child: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: thumb,
                  side: const BorderSide(color: Color(0xFF405C53)),
                  minimumSize: const Size(0, 48),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => _step(1),
                child: Tooltip(
                  message: tr('أسفل القائمة', 'Descendre', 'Scroll down'),
                  child: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
