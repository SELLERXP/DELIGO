import 'package:flutter/material.dart';
import 'deligo_design.dart';

/// Navigation shell only. Business screens keep their own controllers.
class DeligoPremiumDrawer extends StatelessWidget {
  const DeligoPremiumDrawer({super.key, required this.language,
    required this.children, this.driver = false});
  final int language;
  final bool driver;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Drawer(
    backgroundColor: deligoPaper,
    child: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      DecoratedBox(decoration: deligoHeroDecoration, child: Padding(
        padding: const EdgeInsets.all(20),
        child: DeligoBrandTitle(driver: driver, onDark: true),
      )),
      const SizedBox(height: 16),
      ...children,
    ])),
  );
}

class DeligoMenuItem extends StatelessWidget {
  const DeligoMenuItem({super.key, required this.icon, required this.title,
    required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 52,
    leading: Icon(icon, color: deligoGreen),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    onTap: onTap,
  );
}

class DeligoLanguageTile extends StatelessWidget {
  const DeligoLanguageTile({super.key, required this.language, required this.onChanged});
  final int language;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: DropdownButtonFormField<int>(
      initialValue: language,
      isExpanded: true,
      decoration: InputDecoration(prefixIcon: const Icon(Icons.language_outlined),
        labelText: ['اللغة','Langue','Language'][language]),
      items: const [
        DropdownMenuItem(value: 0, child: Text('العربية')),
        DropdownMenuItem(value: 1, child: Text('Français')),
        DropdownMenuItem(value: 2, child: Text('English')),
      ],
      onChanged: (value) { if (value != null) onChanged(value); },
    ),
  );
}
