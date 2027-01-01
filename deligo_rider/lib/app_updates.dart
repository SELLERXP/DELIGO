import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// These constants match the version in each app's pubspec.yaml.
const deligoBuildNumber = 4;
const deligoAppVersion = '1.2.1';
const deligoVersionManifest = 'https://deligo-dz.pages.dev/downloads.json';
const deligoDownloadCenter = 'https://deligo-dz.pages.dev/downloads/';

/// No arbitrary URL, metadata or an unverified APK is offered by an update check.
int? publishedBuild(Object? payload, String role) {
  if (!['rider', 'driver', 'partner'].contains(role) ||
      payload is! Map ||
      payload['schema'] != 1 ||
      payload['apps'] is! Map)
    return null;
  final entry = (payload['apps'] as Map)[role];
  if (entry is! Map) return null;
  final uri = Uri.tryParse(entry['url']?.toString() ?? '');
  final hash = entry['sha256'];
  final size = entry['bytes'];
  final version = entry['version'];
  final build = entry['build'];
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'github.com' ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !uri.path.startsWith('/SELLERXP/DELIGO/releases/download/') ||
      !uri.path.toLowerCase().endsWith('.apk') ||
      hash is! String ||
      !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash) ||
      size is! int ||
      size <= 0 ||
      version is! String ||
      !RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(?:[-.][a-zA-Z0-9]+)*$')
          .hasMatch(version) ||
      build is! int ||
      build <= 0)
    return null;
  return build;
}

class DeligoUpdateButton extends StatelessWidget {
  const DeligoUpdateButton({
    super.key,
    required this.language,
    required this.role,
  });
  final int language;
  final String role;
  String t(String ar, String fr, String en) => [ar, fr, en][language];
  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(Uri.parse(deligoDownloadCenter),mode:LaunchMode.externalApplication)) return;
    } catch (_) { /* show the verified address instead */ }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text(deligoDownloadCenter)));
    }
  }
  Future<void> _check(BuildContext context) async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        role == 'admin') {
      await _open(context);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _UpdateDialog(language: language, role: role),
    );
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => _check(context),
    icon: const Icon(Icons.system_update_alt_outlined),
    label: Text(
      t(
        'الإصدارات والتحديثات',
        'Versions et mises à jour',
        'Versions & updates',
      ),
    ),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.language, required this.role});
  final int language;
  final String role;
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  late final Future<int?> _latest = _fetch();
  String t(String ar, String fr, String en) => [ar, fr, en][widget.language];
  Future<int?> _fetch() async {
    final response = await http
        .get(Uri.parse(deligoVersionManifest))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 || response.bodyBytes.length > 65536)
      throw const FormatException('manifest');
    return publishedBuild(jsonDecode(response.body), widget.role);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('تحديثات DELIGO', 'Mises à jour DELIGO', 'DELIGO updates')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t('نسختك:', 'Votre version :', 'Your version:') +
              ' $deligoAppVersion ($deligoBuildNumber)',
        ),
        const SizedBox(height: 12),
        FutureBuilder<int?>(
          future: _latest,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done)
              return const LinearProgressIndicator();
            if (snapshot.hasError)
              return Text(
                t(
                  'تعذر التحقق من التحديث.',
                  'Vérification impossible.',
                  'Unable to check for updates.',
                ),
              );
            if (snapshot.data == null)
              return Text(
                t(
                  'لا يوجد APK موثّق منشور بعد.',
                  'Aucun APK vérifié publié.',
                  'No verified APK published yet.',
                ),
              );
            if (snapshot.data! > deligoBuildNumber)
              return Text(
                t(
                  'نسخة أحدث متاحة في مركز التحميل الرسمي.',
                  'Une version plus récente est disponible.',
                  'A newer version is available.',
                ),
              );
            return Text(
              t(
                'لا يتوفر تحديث أحدث.',
                'Pas de version plus récente.',
                'No newer version available.',
              ),
            );
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('إغلاق', 'Fermer', 'Close')),
      ),
      FilledButton(
        onPressed: () async {
          try {
            if (!await launchUrl(
                  Uri.parse(deligoDownloadCenter),
                  mode: LaunchMode.externalApplication,
                ) &&
                context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text(deligoDownloadCenter)),
              );
            }
          } catch (_) {
            if (context.mounted)
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text(deligoDownloadCenter)),
              );
          }
        },
        child: Text(t('مركز التحميل', 'Téléchargements', 'Download centre')),
      ),
    ],
  );
}
