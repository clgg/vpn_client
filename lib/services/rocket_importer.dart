import 'dart:convert';
import 'dart:io';

import '../models/rocket_profile.dart';

class RocketImporter {
  Future<RocketProfile> importFromText(String input) async {
    final text = input.trim();
    if (text.isEmpty) {
      throw const FormatException('请输入导入链接或配置 JSON');
    }

    if (text.startsWith('{')) {
      final json = jsonDecode(text) as Map<String, dynamic>;
      return RocketProfile.fromRocketJson(json);
    }

    final link = RocketImportLink.parse(text);
    final payload = await _fetch(link.requestUri());
    final json = jsonDecode(payload) as Map<String, dynamic>;
    return RocketProfile.fromRocketJson(
      json,
      sourceUrl: link.profileUrl.toString(),
      token: link.token,
    );
  }

  Future<String> _fetch(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('配置下载失败: HTTP ${response.statusCode}', uri: uri);
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }
}
