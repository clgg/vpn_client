import 'dart:convert';

class RocketProfile {
  const RocketProfile({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.core,
    required this.singBoxConfig,
    this.sourceUrl,
    this.token,
  });

  final String id;
  final String name;
  final DateTime updatedAt;
  final String core;
  final Map<String, dynamic> singBoxConfig;
  final String? sourceUrl;
  final String? token;

  bool get isSingBox => core == 'sing-box';

  factory RocketProfile.fromRocketJson(
    Map<String, dynamic> json, {
    String? sourceUrl,
    String? token,
  }) {
    final profileId =
        (json['profile_id'] ?? json['id'] ?? '').toString().trim();
    final name = (json['name'] ?? '未命名配置').toString().trim();
    final core = (json['core'] ?? 'sing-box').toString().trim();
    final singBox = json['sing_box'];
    if (profileId.isEmpty) {
      throw const FormatException('配置缺少 profile_id');
    }
    if (core != 'sing-box') {
      throw FormatException('暂不支持的核心: $core');
    }
    if (singBox is! Map<String, dynamic>) {
      throw const FormatException('配置缺少 sing_box 对象');
    }
    return RocketProfile(
      id: profileId,
      name: name.isEmpty ? profileId : name,
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now(),
      core: core,
      singBoxConfig: singBox,
      sourceUrl: sourceUrl,
      token: token,
    );
  }

  factory RocketProfile.fromStoredJson(Map<String, dynamic> json) {
    return RocketProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      updatedAt: DateTime.parse(json['updated_at'] as String),
      core: json['core'] as String,
      singBoxConfig: Map<String, dynamic>.from(json['sing_box'] as Map),
      sourceUrl: json['source_url'] as String?,
      token: json['token'] as String?,
    );
  }

  Map<String, dynamic> toStoredJson() {
    return {
      'id': id,
      'name': name,
      'updated_at': updatedAt.toIso8601String(),
      'core': core,
      'sing_box': singBoxConfig,
      if (sourceUrl != null) 'source_url': sourceUrl,
      if (token != null) 'token': token,
    };
  }

  String encode() => jsonEncode(toStoredJson());

  static RocketProfile decode(String value) {
    return RocketProfile.fromStoredJson(
        jsonDecode(value) as Map<String, dynamic>);
  }
}

class RocketImportLink {
  const RocketImportLink({
    required this.profileUrl,
    this.token,
  });

  final Uri profileUrl;
  final String? token;

  factory RocketImportLink.parse(String value) {
    final uri = Uri.parse(value.trim());
    if (uri.scheme != 'clgrocket') {
      throw const FormatException('只支持 clgrocket://profile 导入链接');
    }
    if (uri.host != 'profile') {
      throw const FormatException('导入链接类型不正确');
    }
    final url = uri.queryParameters['url'];
    if (url == null || url.trim().isEmpty) {
      throw const FormatException('导入链接缺少配置地址');
    }
    final profileUrl = Uri.parse(url);
    if (profileUrl.scheme != 'https' && profileUrl.scheme != 'http') {
      throw const FormatException('配置地址必须是 http 或 https');
    }
    return RocketImportLink(
      profileUrl: profileUrl,
      token: uri.queryParameters['token'],
    );
  }

  Uri requestUri() {
    if (token == null ||
        token!.isEmpty ||
        profileUrl.queryParameters.containsKey('token')) {
      return profileUrl;
    }
    return profileUrl.replace(
      queryParameters: {
        ...profileUrl.queryParameters,
        'token': token!,
      },
    );
  }
}
