import 'dart:convert';

import 'package:http/http.dart' as http;

/// Where releases are published. Public endpoint, no token required.
const String kReleasesApi =
    'https://api.github.com/repos/projecthellhound/JARVIS-Mobile/releases/latest';

/// Stable link that always resolves to the newest universal build.
const String kLatestApkUrl =
    'https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk';

/// A release newer than the one running.
class AvailableUpdate {
  final String version;
  final String currentVersion;
  final String notes;
  final String apkUrl;
  final int? sizeBytes;
  final String? digest;

  const AvailableUpdate({
    required this.version,
    required this.currentVersion,
    required this.notes,
    required this.apkUrl,
    this.sizeBytes,
    this.digest,
  });
}

/// Compare two dotted version strings.
///
/// Returns negative when [a] precedes [b], zero when equal, positive after.
/// Leading `v` and any `+build` suffix are ignored, and missing components
/// count as zero so `1.2` and `1.2.0` compare equal. Non-numeric segments sort
/// before numeric ones, which keeps a `1.1.0-beta` behind `1.1.0`.
int compareVersions(String a, String b) {
  List<String> parts(String v) {
    var s = v.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    s = s.split('+').first; // build metadata never affects ordering
    return s.split('.');
  }

  final pa = parts(a);
  final pb = parts(b);
  final n = pa.length > pb.length ? pa.length : pb.length;

  for (var i = 0; i < n; i++) {
    final sa = i < pa.length ? pa[i] : '0';
    final sb = i < pb.length ? pb[i] : '0';

    // "0-beta" is a pre-release of 0; split the numeric head from the rest.
    final ma = RegExp(r'^(\d*)(.*)$').firstMatch(sa)!;
    final mb = RegExp(r'^(\d*)(.*)$').firstMatch(sb)!;
    final na = int.tryParse(ma.group(1) ?? '') ?? 0;
    final nb = int.tryParse(mb.group(1) ?? '') ?? 0;
    if (na != nb) return na < nb ? -1 : 1;

    final ta = ma.group(2) ?? '';
    final tb = mb.group(2) ?? '';
    if (ta != tb) {
      if (ta.isEmpty) return 1; // 1.1.0 is newer than 1.1.0-beta
      if (tb.isEmpty) return -1;
      return ta.compareTo(tb);
    }
  }
  return 0;
}

/// Looks for a newer published build.
///
/// Sideloaded apps have no store to tell them they are stale, so without this
/// a user who installed v1.0.0 never learns anything came after it.
///
/// Every build from v1.0.0 onward carries the same upload signature, so the
/// download installs over the existing app and keeps its data. That is only
/// true while the signing key stays the same — losing it would force users to
/// uninstall, and with it their keys and history.
class UpdateService {
  final http.Client _client;
  final Future<String> Function() _currentVersion;

  UpdateService({
    http.Client? client,
    required Future<String> Function() currentVersion,
  })  : _client = client ?? http.Client(),
        _currentVersion = currentVersion;

  bool checkFailed = false;

  /// Returns the newer release, or null when already current.
  ///
  /// Never throws: a failed check is background noise, not something to
  /// interrupt a conversation over.
  Future<AvailableUpdate?> check({String apiUrl = kReleasesApi}) async {
    checkFailed = true;
    try {
      final current = await _currentVersion();
      final res = await _client.get(
        Uri.parse(apiUrl),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) return null;

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['draft'] == true || json['prerelease'] == true) return null;

      final tag = (json['tag_name'] as String?)?.trim() ?? '';
      if (tag.isEmpty) return null;
      checkFailed = false;
      if (compareVersions(tag, current) <= 0) return null;

      // Prefer the universal APK: it installs on any device, and a user being
      // offered an update is not in a position to know their own ABI.
      String url = kLatestApkUrl;
      int? size;
      String? digest;
      final assets = json['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is! Map) continue;
          if (a['name'] == 'jarvis.apk') {
            url = a['browser_download_url'] as String? ?? url;
            size = a['size'] as int?;
            digest = a["digest"] as String?;
            break;
          }
        }
      }

      return AvailableUpdate(
        version: tag,
        currentVersion: current,
        notes: (json['body'] as String?)?.trim() ?? '',
        apkUrl: url,
        sizeBytes: size,
        digest: digest,
      );
    } catch (_) {
      checkFailed = true;
      // Offline, rate-limited, or malformed: simply nothing to report.
      return null;
    }
  }

  void dispose() => _client.close();
}
