import 'package:shared_preferences/shared_preferences.dart';

import '../models/rocket_profile.dart';

class ProfileStore {
  static const _profilesKey = 'rocket_profiles';
  static const _selectedKey = 'selected_profile_id';

  Future<List<RocketProfile>> loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs
            .getStringList(_profilesKey)
            ?.map(RocketProfile.decode)
            .toList() ??
        [];
  }

  Future<String?> loadSelectedId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_selectedKey);
  }

  Future<void> saveProfiles(List<RocketProfile> profiles,
      {String? selectedId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _profilesKey, profiles.map((profile) => profile.encode()).toList());
    if (selectedId == null || selectedId.isEmpty) {
      await prefs.remove(_selectedKey);
    } else {
      await prefs.setString(_selectedKey, selectedId);
    }
  }
}
